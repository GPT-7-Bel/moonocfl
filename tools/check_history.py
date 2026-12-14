"""Run after moon build --target js. All inputs are disposable, authored objects."""
import copy
import hashlib
import json
import tempfile
from pathlib import Path

from check_example import cli, file_tree
from example import make_object, save_inventory


def read(folder):
    return json.loads((folder / "inventory.json").read_bytes())


def reject(root, output, code, path, reason):
    before = file_tree(root)
    for action in (("verify", root), ("restore", root, "v1", output)):
        result = cli(*action, ok=False)
        errors = result["checks"]["errors"]
        assert any(e["code"] == code and e["path"] == path and reason in e["detail"]
                   for e in errors), errors
        if action[0] == "restore":
            assert result["restored"] == 0 and not output.exists()
    assert file_tree(root) == before


def history(work):
    root = work / "object"
    truth = make_object(root, upgraded=True)
    output = work / "blocked"
    first = root / "v1"
    old, head = read(first), read(root)
    data = bytes(range(256))
    shared = hashlib.sha512(data).hexdigest()
    notes = hashlib.sha512(b"Field notebook, first reading\n").hexdigest()
    alias = "v1/content/copy"
    (root / alias).write_bytes(data)
    head["manifest"][shared].append(alias)
    save_inventory(root, head)
    save_inventory(root / "v2", head)

    # Both inventory sidecars are correct. All version states are unchanged.
    reject(root, output, "history.location", alias, "missing_from_history")
    old["manifest"][shared].insert(0, alias)
    save_inventory(first, old)
    assert not cli("verify", root)["checks"]["errors"]
    moved = copy.deepcopy(old)
    moved["manifest"][shared][0] = "v1/content/phantom"
    save_inventory(first, moved)
    reject(root, output, "history.location", "v1/content/phantom", "missing_from_root")
    swap = copy.deepcopy(old)
    swap["manifest"][notes], swap["manifest"][shared] = (
        swap["manifest"][shared], swap["manifest"][notes])
    save_inventory(first, swap)
    reject(root, output, "history.location", alias, "reassigned_digest")
    print("PASS history: missing replica, phantom path, swapped digests refused before restore.")

    # Switch primary algorithm and specification, but preserve *all* copies.
    changed = copy.deepcopy(old)
    changed["digestAlgorithm"] = "sha256"
    table = {k: hashlib.sha256((root / paths[0]).read_bytes()).hexdigest()
             for k, paths in old["manifest"].items()}
    changed["manifest"] = {table[k]: paths for k, paths in old["manifest"].items()}
    state = changed["versions"]["v1"]
    state["state"] = {table[k]: paths for k, paths in state["state"].items()}
    (first / "inventory.json.sha512").unlink()
    save_inventory(first, changed)
    assert not cli("verify", root)["checks"]["errors"]
    for v, tree in truth.items():
        dest = work / ("rehash-" + v)
        assert cli("restore", root, v, dest)["restored"] == len(tree)
        assert file_tree(dest) == tree

    # A valid digest of the other file cannot replace a historical digest.
    swapped = copy.deepcopy(changed)
    entries = swapped["manifest"]
    entries[table[shared]], entries[table[notes]] = entries[table[notes]], entries[table[shared]]
    save_inventory(first, swapped)
    reject(root, output, "history.fixity", alias, "digest mismatch")
    failures = cli("verify", root, ok=False)["checks"]["errors"]
    bad = {e["path"]: e["comparison"] for e in failures if e["code"] == "history.fixity"}
    assert set(bad) == {alias, "v1/content/a", "v1/content/b"}
    for path, cmp in bad.items():
        actual = hashlib.sha256((root / path).read_bytes()).hexdigest()
        assert cmp["inventory"] == "v1/inventory.json" and cmp["algorithm"] == "sha256"
        assert cmp["actual"] == actual and cmp["expected"] != actual
    print("PASS migration: SHA-256 to SHA-512 and 1.0 to 1.1, all 5 paths, 3 historical hashes.")


def metadata(work):
    root = work / "three"
    expected = make_object(root)
    head = read(root)
    head["head"] = "v3"
    head["versions"]["v3"] = copy.deepcopy(head["versions"]["v2"])
    (root / "v3").mkdir()
    save_inventory(root / "v3", head)
    save_inventory(root, head)
    # Change two version blocks inside a single intermediate inventory.
    prior = read(root / "v2")
    a, b = prior["versions"].values()
    a.pop("message")
    b["user"]["name"] = "PRIVATE-TEST-NAME"
    b["created"] = "2025-05-30T12:34:56.125+08:00"
    save_inventory(root / "v2", prior)
    warnings = [
        "W011 v2/inventory.json versions/v1/message differs from root",
        "W011 v2/inventory.json versions/v2/created differs from root",
        "W011 v2/inventory.json versions/v2/user differs from root",
    ]
    result = cli("verify", root)["checks"]
    assert result["warnings"] == warnings and not result["errors"], result
    dest = work / "preserved"
    result = cli("restore", root, "v3", dest)
    assert result["warnings"] == warnings and file_tree(dest) == expected["v2"]
    assert "PRIVATE-TEST-NAME" not in json.dumps(result)
    print("PASS metadata: all earlier blocks compared, warning fields retained, values withheld.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        history(Path(folder))
        metadata(Path(folder))
