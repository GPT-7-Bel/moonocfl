# MoonOCFL

Inspect a local [OCFL 1.1 object](https://ocfl.io/1.1/spec/), identify the versions and names affected by damaged files, and recover an earlier dataset to a fresh directory. The MoonBit library reads inventory text. The JS command adds disk access and hashing with Node built-ins.

**0.3.0** · [Source](https://github.com/GPT-7-Bel/moonocfl) · [Mooncakes](https://mooncakes.io/docs/GPT-7-Bel/moonocfl@0.3.0) · [Changes](CHANGELOG.md) · [CI](https://github.com/GPT-7-Bel/moonocfl/actions/workflows/review.yml)

## Try a complete recovery

Use [MoonBit](https://www.moonbitlang.com/download/) with the JS target and Node.js 24. The Linux CI tests the official default channel and `1.0.0-rc2+ca74ebe6d` with Node 24.14.0. To select that release, pass the version to the [official installer](https://cli.moonbitlang.com/install/unix.sh). Example generation and independent checks use Python 3.10+ with assertions enabled. Python is unnecessary for reading an existing object.

In a fresh checkout or [extracted ZIP](https://download.mooncakes.io/user/GPT-7-Bel/moonocfl/0.3.0.zip), run:

```sh
python tools/example.py archive-demo
moon run cmd/moonocfl --target js -- verify archive-demo
moon run cmd/moonocfl --target js -- list archive-demo v2
moon run cmd/moonocfl --target js -- diff archive-demo v1 v2
moon run cmd/moonocfl --target js -- restore archive-demo v2 archive-restored
```

Use `python3` where appropriate. Choose unused directory names on each run. Commands return JSON on stdout. Successful verification can include warnings. A blocking error exits 1 with an error message or a list in `checks.errors`.

| Task | How to read the result |
| --- | --- |
| Check an archive transfer | `verify` checks the declaration, inventories, sidecars, physical paths and bytes. In this example there are no errors or warnings. Damage to `v1/content/b` affects `measure.bin` in v1 and both measurement names in v2. Look at `path` and all `affected` entries. |
| Review an updated deposit | `list` returns sorted logical paths and normalized primary digests. `diff` compares paths in the two states. The notebook digest changes, the old measurement name disappears, and two names have the same digest as the removed one. A missing side is JSON null. |
| Reproduce a cited dataset | `restore` checks the entire object before creating a directory. Three files appear in v2. Both `copies/measure.bin` and `raw/measure.bin` contain bytes 0 through 255. `readme.txt` contains `Field notebook, corrected reading` followed by LF. Each restored file is hashed again. |

Use a stable read-only input snapshot, a private writable output parent and a fresh destination outside the object. Existing destinations are never merged. Copy errors trigger cleanup of the directory just created. The source must remain unchanged throughout the operation. Logical names must be representable on the destination filesystem. Links on traversed object paths are rejected. The reader does not preserve filesystem permissions or timestamps.

### Read an upgraded object

```sh
python tools/example.py upgraded-demo --upgraded
moon run cmd/moonocfl --target js -- verify upgraded-demo
moon run cmd/moonocfl --target js -- restore upgraded-demo v1 original
moon run cmd/moonocfl --target js -- restore upgraded-demo v2 corrected
```

The v1 inventory is 1.0, the current inventory is 1.1. Expect two and three files respectively. Standalone 1.0 roots are outside this profile.

## Understand historical discrepancies

Each present prior inventory is checked up to **its own head**. A later copy is allowed. An earlier physical copy cannot silently disappear just because another copy still resolves to the same bytes. Inventories using different primary algorithms are compared through the actual paths and freshly computed digests.

| Signal | Meaning and action |
| --- | --- |
| `history.location` | A path is missing from one manifest or assigned to another digest. The detail identifies the inventory. Obtain the correct export before restoring. |
| `history.fixity` | An earlier primary digest fails when the algorithm changes. Check the recorded path, algorithm, expected and actual digest. |
| `inventory.history` | Check the earlier inventory, its sidecar, specification sequence, identity, version names and logical states. The latest copy, if present, must match the root. |
| `content.fixity`, `inventory.fixity` | Primary file content or a declared additional digest failed. Even a single incorrect MD5 stops recovery. |
| `W011` | An earlier version block has different `created`, `message` or `user` values. For example, `W011 v2/inventory.json versions/v1/message differs from root` points to the v1 block in the v2 inventory. Values stay out of the warning. Data recovery remains available. |
| `W010` | A version inventory is absent. It cannot corroborate the history. The current inventory remains usable. |

Checks support SHA-512 and SHA-256 primary hashes. Root and historical declarations for MD5, SHA-1, SHA-256, SHA-512 and BLAKE2b-512 are recomputed. The identical head copy is counted once. See `checks.fixity.passed`, `failed` and `skipped`. Unsupported optional algorithms generate warnings and are not verified. Metadata-only commands (`list`, `diff`) use the root inventory without hashing files.

## Library

In a separate MoonBit module, run `moon add GPT-7-Bel/moonocfl@0.3.0`.

Import the package in the new executable's `moon.pkg`:

```moonbit
import {
  "GPT-7-Bel/moonocfl" @ocfl,
}
pkgtype(kind: "executable")
```

Use this `main.mbt` and run `moon run . --target js`. This small in-memory
example uses a synthetic digest to demonstrate logical lookup without disk I/O.

```moonbit
fn main {
  let digest = "a".repeat(64)
  let text =
    $|{"id":"urn:lab","type":"https://ocfl.io/1.1/spec/#inventory","digestAlgorithm":"sha256","head":"v1","manifest":{"\{digest}":["v1/content/a"]},"versions":{"v1":{"created":"2026-12-01T08:00:00Z","state":{"\{digest}":["raw/a","copies/a"]}}}}
  let inv = @ocfl.parse_inventory(text) catch { e => abort(e.to_string()) }
  let entries = inv.list("v1") catch { e => abort(e.to_string()) }
  println(Json(entries.map(e => e.path)).stringify())
}
```

This prints `["copies/a","raw/a"]`. For real UTF-8 inventory text use `@ocfl.parse_inventory` on the root and `@ocfl.parse_version_inventory` on a prior copy. The caller owns disk access.

- `root.diff(before, after)` and `root.references(digest)` return logical changes and all version/name uses.
- `root.locations()` maps every physical path to its primary digest. `root.location_changes(prior)` compares the path sets and, if algorithms match, their assignments. When algorithms differ the CLI additionally checks the file bytes.
- `prior.metadata["v1"].changed_fields(root.metadata["v1"])` returns only changed field names. Optional fields are distinguished from empty text. Timestamps are compared as written. The library contains the actual metadata, so handle its values privately.

See [public interfaces](https://github.com/GPT-7-Bel/moonocfl/blob/main/pkg.generated.mbti).

## Independently reproduce the results

```sh
moon check --target js
moon test --target js
moon build --target js
python tools/check_example.py
python tools/check_history.py
python tools/check_boundaries.py
python tools/check_consumer.py
```

The consumer uses a new module, verifies the exact registry version and runs both the README example and a second test of the exported API. Use `--local` only for a development copy before publication. The other checks use hand-authored byte trees, Python hashlib and disposable malformed objects. They test mixed hash histories, duplicate copies, changed metadata across three versions and rollback after an output error.

Clone the [upstream fixtures](https://github.com/OCFL/fixtures/tree/d323fc207126becec066998b43408d998bf0fb1b/1.1) **outside** the project. Use a clean, byte-preserving checkout. The following commands run from the module root:

```sh
git clone --config core.autocrlf=false https://github.com/OCFL/fixtures.git ../ocfl-fixtures
git -C ../ocfl-fixtures checkout d323fc207126becec066998b43408d998bf0fb1b
python tools/check_official.py --fixture ../ocfl-fixtures/1.1/good-objects/updates_all_actions
python tools/check_compatibility.py ../ocfl-fixtures/1.1
python tools/check_matrix.py ../ocfl-fixtures/1.1
```

- The four-version reference has 2, 4, 3 and 4 logical files. The test checks three adjacent diffs and eight references after altering a disposable copy.
- E093 has a correct SHA-512 and an incorrect MD5 for `v1/content/test.txt`. Both verification and restoration must exit 1 and leave no new directory.
- The matrix pins the contents of all 611 files across the object suites. It checks 12 clean objects and 13 objects with warnings, covering 39 versions, 64 restored files and 14 adjacent comparisons. All 55 bad objects must fail verification and restoration. Some objects violate several rules. The first error can differ from the fixture name.

## Scope and sources

This is a local, read-only recovery tool for individual objects. It does not author new versions, discover repositories, interpret extension behavior, contact remote stores or certify every [OCFL validation code](https://ocfl.io/1.1/spec/validation-codes.html). URI and extension name warnings use simple syntax checks. Date validation checks the calendar, seconds and timezone without a historical leap-second table. Digest strings may use mixed-case hex, but state keys must match the exact manifest spelling. A passing report covers the documented checks.

Original implementation developed with AI assistance, released under the [MIT license](LICENSE). MoonBit implements inventory parsing, history comparisons, validation policies and recovery control. The Node adapter reads files, streams hashes and creates output paths. Python and Git are test tools. Example bytes are generated by this project. OCFL reference data and modified test copies are never included in the module.
