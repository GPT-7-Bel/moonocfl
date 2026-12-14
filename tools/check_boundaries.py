"""Synthetic recovery regression cases, never read or modify a real archive."""
import hashlib
import os
from pathlib import Path
import tempfile

from check_example import cli, file_tree
from example import save_inventory


def run(work):
    root = work / "collection"
    prefix = "v001/payload/"
    physical = prefix + "bytes"
    data = bytes(range(256)) * 1025 + b"end"
    digest = hashlib.sha512(data).hexdigest()
    first = root / "v001"
    second = root / "v002"
    (first / "payload").mkdir(parents=True)
    second.mkdir()
    (root / physical).write_bytes(data)
    (root / "0=ocfl_object_1.1").write_bytes(b"ocfl_object_1.1\r\n")
    detail = dict(created="2026-12-12T10:01:05.078+08:00", message="Observation",
                  user={"name": "Lab", "address": "urn:example:lab"})
    v1 = dict(detail, state={digest: ["raw/a.bin"]})
    inv = dict(id="urn:example:study", head="v001", digestAlgorithm="sha512",
               type="https://ocfl.io/1.0/spec/#inventory", contentDirectory="payload",
               versions={"v001": v1}, manifest={digest: [physical]})
    save_inventory(first, inv)
    inv["type"] = "https://ocfl.io/1.1/spec/#inventory"
    inv["head"] = "v002"
    names = ["raw/a.bin", "记录/副本.bin"]
    inv["versions"]["v002"] = dict(detail, state={digest: names})

    def write_head():
        save_inventory(root, inv)
        save_inventory(second, inv)

    write_head()
    before = file_tree(root)
    dest = work / "recovered"
    assert cli("diff", root, "v001", "v002") == [
        {"path": names[1], "before": None, "after": digest}
    ]
    report = cli("restore", root, "v002", dest)
    assert report["restored"] == 2 and report["warnings"] == ["W001 zero-padded versions"]
    assert file_tree(dest) == {path: data for path in names}
    assert file_tree(root) == before
    print("PASS padded upgrade, custom content, multi-chunk bytes, Unicode and duplicate names.")

    # An error materializing the second name must clean only the new directory.
    names.append("z" * 310)
    write_head()
    failed = work / "too-long"
    assert "error" in cli("restore", root, "v002", failed, ok=False)
    assert not failed.exists()
    names.pop()
    write_head()
    assert file_tree(root) == before
    assert file_tree(dest) == {path: data for path in names}

    extra = second / "outside.txt"
    extra.write_bytes(b"not inventory data")
    error, = cli("verify", root, ok=False)["checks"]["errors"]
    assert (error["code"], error["path"]) == ("layout.version", "v002/outside.txt")
    extra.unlink()
    old = first / "inventory.json"
    original = old.read_bytes()
    old.write_bytes(original.replace(b'"state":', b'"state": {}, "state":', 1))
    (first / "inventory.json.sha512").write_text(
        hashlib.sha512(old.read_bytes()).hexdigest() + " inventory.json\n", encoding="ascii")
    error, = cli("restore", root, "v002", failed, ok=False)["checks"]["errors"]
    assert "duplicate" in error["detail"].lower() and not failed.exists()
    save_inventory(first, dict(inv, type="https://ocfl.io/1.0/spec/#inventory",
                               head="v001", versions={"v001": v1}))
    assert file_tree(root) == before
    print("PASS output rollback, preserved neighbor, extra version file and duplicate JSON key.")

    if os.name == "posix":
        linked = root / physical
        outside = work / "outside"
        linked.rename(outside)
        linked.symlink_to(outside)
        result = cli("restore", root, "v001", failed, ok=False)
        assert result["restored"] == 0 and not failed.exists()
        assert outside.read_bytes() == data
        print("PASS linked payload refused without modifying the target.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        run(Path(tmp))
