# MoonOCFL

MoonOCFL helps a digital archive inspect a local [Oxford Common File Layout 1.1 object](https://ocfl.io/1.1/spec/), identify which versions use damaged content, and recover a selected version with its original logical names. The inventory parser and version operations are implemented in MoonBit. The JS command uses Node's standard filesystem and crypto modules. No third-party runtime dependencies.

## Try a complete recovery

Use MoonBit with the JS target, Node.js 24 and Python 3.10 or newer. Run the following from a fresh checkout or from the unpacked Mooncakes module. Use new names for the example and recovered directories.

```sh
python tools/example.py archive-demo
moon run cmd/moonocfl --target js -- verify archive-demo
moon run cmd/moonocfl --target js -- list archive-demo v2
moon run cmd/moonocfl --target js -- diff archive-demo v1 v2
moon run cmd/moonocfl --target js -- restore archive-demo v2 archive-restored
```

The example contains a field notebook and a binary measurement. In v2 the notebook is corrected and the measurement has two logical names. The restore result reports three files. Both `copies/measure.bin` and `raw/measure.bin` contain the bytes 0 through 255. `readme.txt` contains `Field notebook, corrected reading` followed by LF. The command rehashes every output file.

| User task | Command and observable result |
| --- | --- |
| An archive operator checks a transfer | `verify OBJECT` checks inventory sidecars and physical content. A damaged shared file returns exit code 1 and lists affected versions and logical paths. |
| A repository curator reviews a revised deposit | `diff OBJECT v1 v2` reports the union of changed logical names and their before/after digests. A missing side is JSON null. Renames appear as removal plus addition. |
| A research data manager retrieves a cited dataset | `list OBJECT VERSION` lists that version. `restore OBJECT VERSION NEW_DIR` verifies the object, creates a new directory and writes every logical name. An existing destination or one inside the object is rejected. |

Use a stable, read-only input snapshot and a private writable output parent. All commands print JSON. Metadata queries use the root inventory. Verification and restoration additionally inspect the on-disk object. A missing optional historical inventory produces a warning. A blocking failure returns a nonzero exit status.

## Library

Add `GPT-7-Bel/moonocfl@0.2.0` to the consumer's `moon.mod` imports and `"GPT-7-Bel/moonocfl" @ocfl` to its `moon.pkg` imports. The library accepts UTF-8 inventory text already read by the caller. For example, this function returns every logical path in the requested version in lexical order.

```moonbit
fn paths(text : String, version : String) -> Array[String] raise {
  let inventory = @ocfl.parse_inventory(text)
  inventory.list(version).map(entry => entry.path)
}
```

`inventory.diff(before, after)` compares logical states and `inventory.references(digest)` locates aliases across versions. See the [public interface](https://github.com/GPT-7-Bel/moonocfl/blob/main/pkg.generated.mbti).

## Compatibility and delivery scope

The target is a **local OCFL 1.1 object reader and recovery tool**. The unit of work is one object directory with one root inventory. Version creation, storage-root layout discovery, remote object stores and extension-specific behavior are outside the project.

| OCFL 1.1 object behavior | Version 0.2.0 | Final project target |
| --- | --- | --- |
| Version state and content addressing | SHA-512 and SHA-256 primary digests, mixed-case hex, padded version names, custom content directories, alias-preserving list/diff/restore | Retain these behaviors with independent good and bad fixture coverage |
| Inventory and physical evidence | Declaration, root and present 1.0/1.1 history sidecars, historical logical-state consistency, latest inventory equality, streamed checks of every manifest location, unexpected content and nested empty directories | Add historical manifest-location validation and metadata consistency warnings; add a negative reference-fixture matrix |
| Additional fixity and validation reporting | Every declared MD5, SHA-1, SHA-256, SHA-512 and BLAKE2b-512 value in the root and earlier inventories is compared against the physical file | Keep the five algorithms covered by positive and negative tests, including declarations found only in prior versions |
| Input and output boundaries | Local 1.1 root with 1.0 or 1.1 version inventories in nondecreasing order, regular files, fresh destination, links rejected on traversed input paths, destination spelling must be representable on the host | Maintain a reproducible local recovery profile. Standalone 1.0 roots and full repository certification are outside this target |

In `verify` output, `checks.fixity.passed` and `failed` count declared file digests by algorithm. The identical latest inventory and root are counted once. Unsupported optional algorithms appear in `skipped` and `warnings`. Each mismatch gives the inventory, physical path, algorithm, expected and actual digest, and the affected logical paths. A failed check stops restoration before a destination is created.

The CLI is tested on the JS backend. This release does not implement the complete set of normative OCFL validation codes. A successful verification covers the checks listed above.

## Independently reproduce the results

```sh
moon test --target js
moon build --target js
python tools/check_example.py
python tools/check_official.py
```

The first Python check uses independently authored expected byte trees and Python's hashlib for both primary algorithms. It also checks changed history, extra files, damaged data and refused destinations. The second downloads just the pinned [official four-version reference object](https://github.com/OCFL/fixtures/tree/d323fc207126becec066998b43408d998bf0fb1b/1.1/good-objects/updates_all_actions) into a temporary directory. It checks the full trees (2, 4, 3 and 4 files), all three adjacent diffs and all eight affected references after a disposable payload is altered. Use `--fixture PATH` for an offline copy of that revision or `--gh` for GitHub CLI downloads. Tests never modify the supplied reference object.

To reproduce the two compatibility checks, use the same JS build and a byte-preserving checkout of the official fixtures.

```sh
git clone --config core.autocrlf=false https://github.com/OCFL/fixtures.git ocfl-fixtures
git -C ocfl-fixtures checkout d323fc207126becec066998b43408d998bf0fb1b
python tools/check_compatibility.py ocfl-fixtures/1.1
```

The script compares all five restored logical files across the two versions of an upgraded object against original bytes. For a standalone example use `python tools/example.py upgraded-demo --upgraded`. The official E093 object's SHA-512 passes, but its MD5 for `v1/content/test.txt` differs. Both verify and restore must return exit code 1, with zero restored files and no destination.

The MIT license covers this project's source. The offline example is generated from original data. The upstream reference object stays outside the distribution. See the [automated checks](https://github.com/GPT-7-Bel/moonocfl/actions/workflows/review.yml).
