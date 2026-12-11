"""Restore all four versions of the OCFL reference object; keep downloads temporary."""
import argparse
import base64
import hashlib
import json
import shutil
import subprocess
import tempfile
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from check_example import cli, file_tree

REV = "d323fc207126becec066998b43408d998bf0fb1b"
PREFIX = "1.1/good-objects/updates_all_actions/"
DIRECTORY = "my_content/"
DRACULA = DIRECTORY + "dracula.txt"
COPY = DIRECTORY + "a_second_copy_of_dracula.txt"
THIRD = DIRECTORY + "another_directory/a_third_copy_of_dracula.txt"
POE = DIRECTORY + "poe.txt"
RENAME = DIRECTORY + "poe-nevermore.txt"
DUNWICH = DIRECTORY + "dunwich.txt"

# Expected logical names and source bytes from the reference object's four
# documented actions, independent of MoonOCFL and its parsed inventories.
A = "v1/content/" + DRACULA
B = "v1/content/" + POE
C = "v3/content/" + RENAME
D = "v4/content/" + DUNWICH
STATES = {
    "v1": {DRACULA:A, POE:B},
    "v2": {DRACULA:A, COPY:A, THIRD:A, RENAME:B},
    "v3": {DRACULA:A, THIRD:A, RENAME:C},
    "v4": {DRACULA:A, THIRD:A, RENAME:C, DUNWICH:D},
}


def download(root, use_gh):
    def api(route):
        endpoint = "repos/OCFL/fixtures/" + route
        if use_gh:
            return json.loads(subprocess.check_output(["gh", "api", endpoint]))
        req = urllib.request.Request("https://api.github.com/" + endpoint,
                                     headers={"User-Agent": "MoonOCFL-reference-check"})
        with urllib.request.urlopen(req, timeout=45) as response:
            return json.load(response)

    tree = api(f"git/trees/{REV}?recursive=1")
    assert not tree["truncated"]
    files = [item for item in tree["tree"] if item["path"].startswith(PREFIX) and item["type"] == "blob"]
    assert len(files) == 15

    def fetch(item):
        rel = item["path"][len(PREFIX):]
        assert all(p not in ("", ".", "..") for p in rel.split("/")) and "\\" not in rel
        data = base64.b64decode(api("git/blobs/" + item["sha"])["content"])
        assert hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest() == item["sha"]
        dest = root / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)

    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(fetch, files))


def verify(root, workspace):
    checks = cli("verify", root)["checks"]
    assert not checks["errors"] and not checks["warnings"]
    reference = {p: (root / p).read_bytes() for p in (A, B, C, D)}
    for version, state in STATES.items():
        expected = {p: reference[src] for p, src in state.items()}
        dest = workspace / version
        assert cli("restore", root, version, dest)["restored"] == len(expected)
        assert file_tree(dest) == expected
        entries = cli("list", root, version)
        assert entries == [{"path": p, "digest": hashlib.sha512(expected[p]).hexdigest()} for p in sorted(expected)]
    for previous, current in zip(STATES, list(STATES)[1:]):
        lhs, rhs = STATES[previous], STATES[current]
        expected = []
        for p in sorted(lhs.keys() | rhs.keys()):
            if lhs.get(p) != rhs.get(p):
                expected.append(dict(path=p, before=hashlib.sha512(reference[lhs[p]]).hexdigest() if p in lhs else None,
                                     after=hashlib.sha512(reference[rhs[p]]).hexdigest() if p in rhs else None))
        assert cli("diff", root, previous, current) == expected
    (root / A).write_bytes(b"damage in disposable object")
    errors = cli("verify", root, ok=False)["checks"]["errors"]
    error, = [item for item in errors if item["code"] == "content.fixity"]
    assert all(item["path"] == A for item in errors)
    assert error["code"] == "content.fixity" and error["path"] == A
    assert error["affected"] == [dict(version=v, path=p) for v, paths in STATES.items()
                                 for p in sorted(paths) if paths[p] == A]
    assert len(error["affected"]) == 8
    print("OCFL 1.1 updates_all_actions: 2/4/3/4 complete files, 3 diffs, 8 corruption references verified.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gh", action="store_true", help="download through an already authenticated gh CLI")
    parser.add_argument("--fixture", type=Path, help="local reference object at the pinned revision")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        workspace = Path(tmp)
        root = workspace / "object"
        if args.fixture:
            shutil.copytree(args.fixture, root)
        else:
            download(root, args.gh)
        verify(root, workspace)
