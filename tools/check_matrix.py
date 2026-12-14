"""Audit the pinned upstream collection. Inputs stay outside the distribution."""
import argparse
import hashlib
import json
import re
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from check_example import cli, file_tree

# SHA-256 of the sorted lines "<relative/path> <file-sha256>\n" for the
# 611 unmodified files in the 3 object suites of OCFL/fixtures 1.1, commit
# d323fc207126becec066998b43408d998bf0fb1b. Never regenerate expectations
# from the program being checked.
EXPECTED = "e18a387b815b3d5efa1f7ef7587dca8d2f4691d97e6c60540b4cac4ab888bf97"
COUNTS = {"good-objects": 12, "warn-objects": 13, "bad-objects": 55}


def signature(base):
    paths = sorted(p.relative_to(base).as_posix()
                   for suite in COUNTS for p in (base / suite).rglob("*") if p.is_file())
    rows = [f"{path} {hashlib.sha256((base/path).read_bytes()).hexdigest()}\n"
            for path in paths]
    return hashlib.sha256("".join(rows).encode()).hexdigest()


def trees(obj):
    inv = json.loads((obj / "inventory.json").read_bytes())
    algorithm = inv["digestAlgorithm"]
    contents = {}
    for digest, places in inv["manifest"].items():
        blobs = [(obj / name).read_bytes() for name in places]
        assert all(hashlib.new(algorithm, b).hexdigest() == digest.lower() for b in blobs)
        assert len(set(blobs)) == 1
        contents[digest] = blobs[0]
    for ver in sorted(inv["versions"], key=lambda v: int(v[1:])):
        state = inv["versions"][ver]["state"]
        files = {path: contents[digest] for digest in state for path in state[digest]}
        sums = {path: hashlib.new(algorithm, blob).hexdigest() for path, blob in files.items()}
        yield ver, files, sums


def accepted(obj, work):
    result = cli("verify", obj)["checks"]
    assert not result["errors"]
    warnings = result["warnings"]
    codes = set(re.findall(r"W[0-9]{3}", obj.name))
    assert {w.split()[0] for w in warnings} == codes, (obj, warnings)
    if "W011" in codes:
        assert warnings == [f"W011 v1/inventory.json versions/v1/{k} differs from root"
                            for k in ("created", "message", "user")]
    earlier, before = None, {}
    versions = paths = diffs = 0
    for version, files, digest in trees(obj):
        target = work / (obj.name + "-" + version)
        assert cli("list", obj, version) == [
            {"path": name, "digest": digest[name]} for name in sorted(digest)
        ]
        assert cli("restore", obj, version, target) == {
            "version": version, "restored": len(files), "warnings": warnings
        }
        assert target.is_dir() and file_tree(target) == files, (obj, version)
        if earlier:
            assert cli("diff", obj, earlier, version) == [
                {"path": p, "before": before.get(p), "after": digest.get(p)}
                for p in sorted(before.keys() | digest.keys()) if before.get(p) != digest.get(p)
            ]
            diffs += 1
        earlier, before = version, digest
        versions += 1
        paths += len(files)
    return versions, paths, diffs, ",".join(sorted(codes)) or "clean"


def rejected(obj, work):
    # Some upstream fixtures violate multiple rules. Require the same
    # diagnostic on both commands, independent of line numbers or OS paths.
    problem = cli("verify", obj, ok=False)
    version = "v01" if (obj / "v01").is_dir() else "v1"
    target = work / obj.name
    restored = cli("restore", obj, version, target, ok=False)
    assert not target.exists(), obj
    if "error" in problem:
        message = problem["error"]
        assert restored.get("error") == message and message and "unknown version" not in message
        detail = message.split("FAILED: ")[-1].rstrip(")")[:75]
    else:
        assert problem["checks"]["errors"]
        assert restored == {"checks": problem["checks"], "restored": 0}
        detail = ",".join(sorted({e["code"] for e in problem["checks"]["errors"]}))
    if obj.name.startswith("E093"):
        assert detail == "inventory.fixity"
    if obj.name.startswith("E092_algorithm"):
        assert "history.fixity" in detail
    if obj.name.startswith("E066_E092"):
        assert "history.location" in detail
    return 0, 0, 0, detail


def main(base):
    if not __debug__:
        raise RuntimeError("Run Python with assertions enabled")
    assert signature(base) == EXPECTED, "Use the pinned 1.1 tree without newline conversion"
    print("fixture tree", EXPECTED, flush=True)
    with tempfile.TemporaryDirectory() as temp, ThreadPoolExecutor(max_workers=3) as pool:
        totals = [0, 0, 0]
        for suite, count in COUNTS.items():
            objects = sorted(x for x in (base / suite).iterdir() if x.is_dir())
            assert len(objects) == count
            check = rejected if suite == "bad-objects" else accepted
            results = [pool.submit(check, obj, Path(temp)) for obj in objects]
            for obj, future in zip(objects, results):
                versions, paths, diffs, detail = future.result()
                print(obj.name, detail, versions, paths, diffs, flush=True)
                totals = [x + y for x, y in zip(totals, [versions, paths, diffs])]
    assert signature(base) == EXPECTED
    print("PASS 12 clean, 13 warning, 55 rejected by verify and restore with no output.")
    print("Verified versions, restored logical files and adjacent diffs:", *totals)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixtures", type=Path, help="Path to the upstream 1.1 directory")
    main(parser.parse_args().fixtures.resolve())
