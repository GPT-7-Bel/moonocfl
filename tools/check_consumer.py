"""Check the exact README and a separate, independently scored library consumer."""
import argparse
import copy
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from example import make_object

MODULE = "GPT-7-Bel/moonocfl"
VERSION = "0.3.0"
ROOT = Path(__file__).resolve().parents[1]


def run(folder, *args):
    p = subprocess.run(args, cwd=folder, encoding="utf-8", capture_output=True, timeout=360)
    if p.returncode:
        raise RuntimeError((args, p.returncode, p.stdout[-600:], p.stderr[-1100:]))
    return p.stdout.strip()


def consumer(work, local):
    pkg, example = re.findall(r"```moonbit\n(.*?)```", (ROOT/"README.md").read_text("utf-8"), re.S)
    client = work / "client"
    client.mkdir()
    assert not any((base/"moon.work").exists() for base in client.parents)
    mod = 'name = "demo/review"\nversion = "0.1.0"\n'
    if local:
        mod += 'import {\n  "' + MODULE + '@' + VERSION + '",\n}\n'
    (client/"moon.mod").write_text(mod, encoding="utf-8")
    (client/"moon.pkg").write_text(pkg, encoding="utf-8")
    entry = client / "main.mbt"
    entry.write_text(example, encoding="utf-8")
    if local:
        package = work / "module"
        package.mkdir()
        for name in [*ROOT.glob("*.mbt"), ROOT / "moon.mod", ROOT / "moon.pkg"]:
            shutil.copyfile(name, package/name.name)
        run(work, "moon", "work", "init", "./module", "./client")
    else:
        run(client, "moon", "add", MODULE + "@" + VERSION)
    tree = json.loads(run(client, "moon", "tree", "--json"))
    dep, = [d for d in tree["modules"] if d["name"] == MODULE]
    kind = dep["source"]["kind"]
    assert dep["version"] == VERSION and kind == ("local" if local else "registry")
    print("moon tree --json:", MODULE, dep["version"], kind, flush=True)
    output = run(client, "moon", "run", ".", "--target", "js")
    assert json.loads(output) == ["copies/a", "raw/a"], output
    print("PASS README", output)

    archive = work / "object"
    original = make_object(archive, upgraded=True)
    root = json.loads((archive/"inventory.json").read_bytes())
    v1 = json.loads((archive/"v1/inventory.json").read_bytes())
    # Keep all logical names and alter just the historical manifest.
    altered = copy.deepcopy(v1)
    shared = hashlib.sha512(bytes(range(256))).hexdigest()
    altered["manifest"][shared] = ["v1/content/substitute"]
    altered["versions"]["v1"].pop("message")

    def literal(value):
        return json.dumps(json.dumps(value))

    entry.write_text("""
fn example() -> Unit raise {
  let root = @ocfl.parse_inventory(%s)
  let prior = @ocfl.parse_version_inventory(%s)
  let changed = @ocfl.parse_version_inventory(%s)
  println(Json(root.list("v2")).stringify())
  println(Json(root.diff("v1", "v2").map(c => (c.path, c.before.map_or(Json::null(),Json::string), c.after.map_or(Json::null(),Json::string)))).stringify())
  println(Json(root.references(root.locations()["v1/content/b"])).stringify())
  println(Json(root.location_changes(prior)).stringify())
  println(Json(root.location_changes(changed)).stringify())
  println(Json(prior.metadata["v1"].changed_fields(changed.metadata["v1"])).stringify())
  println(Json((prior.specification, root.specification, root.algorithm)).stringify())
}
///|
fn main {
  example() catch { err => abort(err.to_string()) }
}
""" % tuple(map(literal, [root, v1, altered])), encoding="utf-8")
    lines = run(client, "moon", "run", ".", "--target", "js").splitlines()
    entries, diff, uses, clean, changes, fields, versions = map(json.loads, lines)
    states = {v: {p: hashlib.sha512(b).hexdigest() for p, b in tree.items()}
              for v, tree in original.items()}
    a, b = states.values()
    assert entries == [{"path": p, "digest": b[p]} for p in sorted(b)]
    assert diff == [[p, a.get(p), b.get(p)] for p in sorted(a.keys() | b.keys()) if a.get(p) != b.get(p)]
    assert uses == [{"version": v, "path": p} for v, tree in states.items()
                    for p in sorted(tree) if tree[p] == shared]
    assert clean == [] and fields == ["message"]
    assert changes == [
        {"path": "v1/content/b", "issue": "missing_from_history", "current": shared},
        {"path": "v1/content/substitute", "issue": "missing_from_root", "historical": shared}
    ], changes
    assert versions == ["1.0", "1.1", "sha512"]
    print("PASS consumer: 3 names, 4 changes, 3 uses, 2 location differences, message change and upgrade.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local", action="store_true", help="test a local copy instead of the registry")
    with tempfile.TemporaryDirectory() as tmp:
        consumer(Path(tmp), parser.parse_args().local)
