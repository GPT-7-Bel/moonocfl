"""Build a new, entirely original two-version object for offline review."""
import argparse
import copy
import hashlib
import json
from pathlib import Path


def save_inventory(directory, inventory):
    algorithm = inventory["digestAlgorithm"]
    data = (json.dumps(inventory, ensure_ascii=False, indent=2) + "\n").encode()
    (directory / "inventory.json").write_bytes(data)
    digest = hashlib.new(algorithm, data).hexdigest()
    (directory / ("inventory.json." + algorithm)).write_bytes(
        f"{digest}\tinventory.json\n".encode()
    )


def make_object(root, algorithm="sha512", upgraded=False):
    root.mkdir()
    (root / "0=ocfl_object_1.1").write_bytes(b"ocfl_object_1.1\n")
    inv = dict(id="urn:example:field-notes", head="v1", digestAlgorithm=algorithm,
               type="https://ocfl.io/1.1/spec/#inventory", manifest={}, versions={})
    notes = b"Field notebook, first reading\n"
    revised = b"Field notebook, corrected reading\n"
    data = bytes(range(256))
    h = lambda payload: hashlib.new(algorithm, payload).hexdigest()
    for v, files, state in [
        ("v1", {"a": notes, "b": data}, {h(notes): ["readme.txt"], h(data): ["measure.bin"]}),
        ("v2", {"c": revised}, {h(revised): ["readme.txt"], h(data): ["raw/measure.bin", "copies/measure.bin"]}),
    ]:
        folder = root / v / "content"
        folder.mkdir(parents=True)
        for name, payload in files.items():
            (folder / name).write_bytes(payload)
            inv["manifest"][h(payload)] = [f"{v}/content/{name}"]
        inv["head"] = v
        inv["versions"][v] = {"created": "2026-12-01T08:00:00Z", "state": copy.deepcopy(state),
                              "message": "Example field observation", "user": {"name": "Example archive", "address": "https://example.org/curator"}}
        version_inventory = dict(inv)
        if upgraded and v == "v1":
            version_inventory["type"] = "https://ocfl.io/1.0/spec/#inventory"
        save_inventory(root / v, version_inventory)
    save_inventory(root, inv)
    return {
        "v1": {"readme.txt": notes, "measure.bin": data},
        "v2": {"readme.txt": revised, "raw/measure.bin": data, "copies/measure.bin": data},
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--algorithm", choices=["sha512", "sha256"], default="sha512")
    parser.add_argument("--upgraded", action="store_true", help="retain the original OCFL 1.0 v1 inventory")
    args = parser.parse_args()
    make_object(args.directory, args.algorithm, args.upgraded)
