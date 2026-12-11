"""Exercise the shipped CLI using Python byte trees, hashlib and the official E093 object."""
import argparse
import copy
import hashlib
import json
import tempfile
from pathlib import Path

from check_example import cli, file_tree
from example import make_object, save_inventory


def read_inventory(directory):
    return json.loads((directory / "inventory.json").read_bytes())


def check_upgrade(work):
    obj = work / "upgraded"
    expected = make_object(obj, upgraded=True)
    assert read_inventory(obj / "v1")["type"] == "https://ocfl.io/1.0/spec/#inventory"
    assert read_inventory(obj)["type"] == read_inventory(obj / "v2")["type"] == "https://ocfl.io/1.1/spec/#inventory"
    report = cli("verify", obj)["checks"]
    assert not report["errors"] and not report["warnings"]
    for version, files in expected.items():
        dest = work / version
        assert cli("restore", obj, version, dest)["restored"] == len(files)
        assert file_tree(dest) == files
    print("Upgrade 1.0 -> 1.1: verify OK, v1 (2 paths) and v2 (3 paths) exact byte trees.")

    head = read_inventory(obj)
    head["head"] = "v3"
    head["versions"]["v3"] = copy.deepcopy(head["versions"]["v2"])
    (obj / "v3").mkdir()
    save_inventory(obj / "v3", head)
    save_inventory(obj, head)
    v1, v2 = read_inventory(obj / "v1"), read_inventory(obj / "v2")
    v1["type"], v2["type"] = v2["type"], v1["type"]
    save_inventory(obj / "v1", v1)
    save_inventory(obj / "v2", v2)
    error, = cli("verify", obj, ok=False)["checks"]["errors"]
    assert error["path"] == "v2/inventory.json" and "downgrade" in error["detail"]
    head["type"] = v2["type"]
    save_inventory(obj, head)
    assert "inventory type" in cli("verify", obj, ok=False)["error"]


def check_algorithms(work):
    obj = work / "algorithms"
    expected = make_object(obj, upgraded=True)
    rel = "v1/content/a"
    names = {"md5": "md5", "sha1": "sha1", "sha256": "sha256", "sha512": "sha512", "blake2b-512": "blake2b"}
    digests = {a: hashlib.new(pyname, expected["v1"]["readme.txt"]).hexdigest() for a, pyname in names.items()}
    history = read_inventory(obj / "v1")
    history["fixity"] = {a: {digest.upper(): [rel]} for a, digest in digests.items()}
    legacy = hashlib.blake2b(expected["v1"]["readme.txt"], digest_size=20).hexdigest()
    history["fixity"]["blake2b-160"] = {legacy: [rel]}
    save_inventory(obj / "v1", history)
    report = cli("verify", obj)["checks"]
    assert report["fixity"]["passed"] == dict.fromkeys(names, 1) and not report["fixity"]["failed"]
    assert len(report["fixity"]["skipped"]) == 1 and "blake2b-160" in report["warnings"][0]
    assert not report["errors"]
    for a, digest in digests.items():
        history["fixity"][a] = {"0" * len(digest): [rel]}
    save_inventory(obj / "v1", history)
    report = cli("verify", obj, ok=False)["checks"]
    assert report["fixity"]["failed"] == dict.fromkeys(names, 1) and not report["fixity"]["passed"]
    assert len(report["errors"]) == len(names)
    for error in report["errors"]:
        comp = error["comparison"]
        assert error["path"] == rel and comp["inventory"] == "v1/inventory.json"
        assert comp["actual"] == digests[comp["algorithm"]] and comp["expected"] == "0" * len(comp["actual"])
    print("Five historical-only algorithms: correct uppercase digests passed, five incorrect digests failed, unsupported extension skipped.")


def check_e093(fixtures, work):
    obj = fixtures / "bad-objects/E093_fixity_digest_mismatch"
    inv = read_inventory(obj)
    rel = "v1/content/test.txt"
    payload = (obj / rel).read_bytes()
    assert inv["manifest"] == {hashlib.sha512(payload).hexdigest(): [rel]}
    expected, = inv["fixity"]["md5"]
    actual = hashlib.md5(payload).hexdigest()
    assert expected != actual and inv["fixity"]["md5"][expected] == [rel]
    dest = work / "refused"
    for action in [("verify", obj), ("restore", obj, "v1", dest)]:
        result = cli(*action, ok=False)
        report = result["checks"]
        assert report["fixity"] == {"passed": {}, "failed": {"md5": 1}, "skipped": []}
        error, = report["errors"]
        assert error["code"] == "inventory.fixity" and error["path"] == rel
        assert error["affected"] == [{"version": "v1", "path": "test.txt"}]
        assert error["comparison"] == dict(inventory="inventory.json", algorithm="md5", expected=expected, actual=actual)
        if action[0] == "restore":
            assert result["restored"] == 0 and not dest.exists()
    print(f"E093: verify and restore rejected {rel}; MD5 expected {expected}, actual {actual}; no destination created.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixtures", type=Path, help="1.1 directory in the pinned OCFL/fixtures checkout")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        check_upgrade(work)
        check_algorithms(work)
        check_e093(args.fixtures, work)
