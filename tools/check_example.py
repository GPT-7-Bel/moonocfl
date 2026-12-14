"""Compare the built CLI against authored byte trees and Python hashlib."""
import hashlib
import json
import subprocess
import tempfile
from pathlib import Path

from example import make_object, save_inventory

REPO = Path(__file__).resolve().parents[1]


def cli(*args, ok=True):
    js = next((REPO / "_build/js/debug/build/cmd/moonocfl").glob("moonocfl.js"))
    result = subprocess.run(["node", js, *map(str, args)], capture_output=True, text=True, encoding="utf-8")
    assert result.returncode == (0 if ok else 1), (args, result.returncode, result.stdout, result.stderr)
    return json.loads(result.stdout)


def file_tree(directory):
    return {path.relative_to(directory).as_posix(): path.read_bytes()
            for path in directory.rglob("*") if path.is_file()}


def check(directory, algorithm):
    root = directory / algorithm
    expected = make_object(root, algorithm)
    checks = cli("verify", root)["checks"]
    warnings = ["W004 inventory.json uses SHA-256"] if algorithm == "sha256" else []
    assert checks == {"errors": [], "warnings": warnings, "fixity": {"passed": {}, "failed": {}, "skipped": []}}
    for version, files in expected.items():
        entries = cli("list", root, version)
        assert entries == [{"path": p, "digest": hashlib.new(algorithm, files[p]).hexdigest()}
                           for p in sorted(files)]
        dest = directory / (algorithm + version)
        assert cli("restore", root, version, dest)["restored"] == len(files)
        assert file_tree(dest) == files
        cli("restore", root, version, dest, ok=False)
        assert file_tree(dest) == files
    old, new = expected.values()
    digest_at = lambda version, path: hashlib.new(algorithm, version[path]).hexdigest() if path in version else None
    diff = [{"path": p, "before": digest_at(old, p), "after": digest_at(new, p)}
            for p in sorted(old.keys() | new.keys()) if old.get(p) != new.get(p)]
    assert cli("diff", root, "v1", "v2") == diff
    cli("list", root, "v3", ok=False)
    inside = root / "output"
    cli("restore", root, "v2", inside, ok=False)
    assert not inside.exists()
    extra = root / "v1/content/untracked"
    extra.write_bytes(b"orphan")
    assert cli("verify", root, ok=False)["checks"]["errors"][0]["path"] == "v1/content/untracked"
    extra.unlink()
    extra.mkdir()
    assert cli("verify", root, ok=False)["checks"]["errors"][0]["code"] == "content.empty_directory"
    extra.rmdir()

    old_inventory = json.loads((root / "v1/inventory.json").read_bytes())
    old_state = old_inventory["versions"]["v1"]["state"]
    next(iter(old_state.values()))[0] = "history-was-altered"
    save_inventory(root / "v1", old_inventory)
    assert cli("verify", root, ok=False)["checks"]["errors"][0]["code"] == "inventory.history"
    (root / "v1/inventory.json").unlink()
    (root / ("v1/inventory.json." + algorithm)).unlink()
    assert cli("verify", root)["checks"]["warnings"] == warnings + ["W010 version inventory absent: v1"]
    shared = root / "v1/content/b"
    shared.write_bytes(b"incorrect")
    error, = cli("verify", root, ok=False)["checks"]["errors"]
    assert error["path"] == "v1/content/b"
    assert error["affected"] == [
        {"version":"v1", "path":"measure.bin"}, {"version":"v2", "path":"copies/measure.bin"},
        {"version":"v2", "path":"raw/measure.bin"}]
    refused = directory / "damaged-output"
    cli("restore", root, "v2", refused, ok=False)
    assert not refused.exists()
    (root / ("inventory.json." + algorithm)).write_bytes(b"incorrect")
    assert "digest" in cli("verify", root, ok=False)["error"]


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        for algorithm in ("sha256", "sha512"):
            check(Path(tmp), algorithm)
    print("Verified both digest algorithms, complete restored trees, diffs, history and corruption impact.")
