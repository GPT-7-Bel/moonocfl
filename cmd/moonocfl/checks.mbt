///|
priv struct Finding {
  code : String
  path : String
  detail : String
  affected : Array[@ocfl.Use]
} derive(ToJson)

///|
priv struct Checks {
  errors : Array[Finding]
  warnings : Array[String]
} derive(ToJson)

///|
fn check_sidecar(
  root : String,
  prefix : String,
  algorithm : String,
) -> String raise {
  let name = prefix + "inventory.json"
  let digest = file_hash(root, name, algorithm)
  let raw = read_text(root, name + "." + algorithm)
  let line = if raw.has_suffix("\r\n") {
    raw[:raw.length() - 2]
  } else if raw.has_suffix("\n") {
    raw[:raw.length() - 1]
  } else {
    raw[:]
  }
  let size = digest.length()
  guard line.length() > size && line[:size].to_lower() == digest else {
    fail("inventory digest mismatch: " + name)
  }
  let suffix = line[size:]
  let filename = suffix.trim_start(chars=" \t")
  guard filename.length() < suffix.length() && filename == "inventory.json" else {
    fail("invalid digest sidecar: " + name)
  }
  digest
}

///|
fn check_history(
  root : String,
  inv : @ocfl.Inventory,
  version : String,
  root_hash : String,
  warnings : Array[String],
) -> Unit raise {
  let prefix = version + "/"
  let name = prefix + "inventory.json"
  let location = checked(checked_kind(root, name, true, false))
  if location == "" {
    warnings.push("version inventory absent: " + version)
    return
  }
  let old = @ocfl.parse_inventory(checked(read_text_host(location)))
  guard old.head == version &&
    old.id == inv.id &&
    old.content_directory == inv.content_directory else {
    fail("historical identity, head or content directory mismatch")
  }
  let historical_hash = check_sidecar(root, prefix, old.algorithm)
  if version == inv.head {
    guard historical_hash == root_hash else {
      fail("latest inventory differs from root inventory")
    }
    return
  }
  for v in old.versions {
    let a = old.list(v)
    let b = inv.list(v)
    guard a.length() == b.length() else {
      fail("historical path count differs: " + v)
    }
    for i, entry in a {
      guard b[i].path == entry.path else {
        fail("historical path differs: " + v + "/" + entry.path)
      }
      let expected = if old.algorithm == inv.algorithm {
        b[i].digest
      } else {
        file_hash(root, inv.manifest[b[i].digest][0], old.algorithm)
      }
      guard entry.digest == expected else {
        fail("historical logical content differs: " + v + "/" + entry.path)
      }
    }
  }
}

///|
fn inspect_object(root : String, inv : @ocfl.Inventory) -> Checks raise {
  let errors = []
  let warnings = []
  let marker = read_text(root, "0=ocfl_object_1.1")
  guard marker == "ocfl_object_1.1\n" || marker == "ocfl_object_1.1\r\n" else {
    fail("invalid OCFL 1.1 object declaration")
  }
  let root_hash = check_sidecar(root, "", inv.algorithm)
  for version in inv.versions {
    check_history(root, inv, version, root_hash, warnings) catch {
      err =>
        errors.push({
          code: "inventory.history",
          path: version + "/inventory.json",
          detail: err.to_string(),
          affected: [],
        })
    }
  }
  let keys = inv.manifest.keys().collect()
  keys.sort_by(String::lexical_compare)
  for digest in keys {
    for path in inv.manifest[digest] {
      try {
        let actual = file_hash(root, path, inv.algorithm)
        if actual != digest {
          fail("expected " + digest + ", found " + actual)
        }
      } catch {
        err =>
          errors.push({
            code: "content.fixity",
            path,
            detail: err.to_string(),
            affected: inv.references(digest),
          })
      }
    }
  }
  let report = { errors, warnings, }
  check_content_tree(root, inv, report)
  report
}
