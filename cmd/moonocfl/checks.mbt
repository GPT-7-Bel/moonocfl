///|
priv struct Comparison {
  inventory : String
  algorithm : String
  expected : String
  actual : String?
} derive(ToJson)

///|
priv struct Finding {
  code : String
  path : String
  detail : String
  affected : Array[@ocfl.Use]
  comparison : Comparison?
} derive(ToJson)

///|
priv struct AdditionalFixity {
  passed : Map[String, Int32]
  failed : Map[String, Int32]
  skipped : Array[String]
} derive(ToJson)

///|
priv struct Checks {
  fixity : AdditionalFixity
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
  previous_spec : String,
  report : Checks,
  actuals : Map[(String, String), String],
  primary_by_path : Map[String, String],
) -> String raise {
  let prefix = version + "/"
  let name = prefix + "inventory.json"
  let location = checked(checked_kind(root, name, true, false))
  if location == "" {
    report.warnings.push("version inventory absent: " + version)
    return previous_spec
  }
  let old = @ocfl.parse_version_inventory(checked(read_text_host(location)))
  guard old.specification >= previous_spec else {
    fail(
      "OCFL specification downgrade from " +
      previous_spec +
      " to " +
      old.specification,
    )
  }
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
    return old.specification
  }
  check_additional(root, old, name, inv, primary_by_path, actuals, report)
  for v in old.versions {
    for field in old.metadata[v].changed_fields(inv.metadata[v]) {
      report.warnings.push(
        "W011 " + name + " versions/" + v + "/" + field + " differs from root",
      )
    }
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
  old.specification
}

///|
fn check_additional(
  root : String,
  inventory : @ocfl.Inventory,
  name : String,
  current : @ocfl.Inventory,
  primary_by_path : Map[String, String],
  actuals : Map[(String, String), String],
  report : Checks,
) -> Unit {
  for algorithm in inventory.unsupported_fixity {
    let message = name + ": skipped unsupported fixity algorithm " + algorithm
    report.fixity.skipped.push(message)
    report.warnings.push(message)
  }
  let algorithms = inventory.fixity.keys().collect()
  algorithms.sort_by(String::lexical_compare)
  for algorithm in algorithms {
    let table = inventory.fixity[algorithm]
    let paths = table.keys().collect()
    paths.sort_by(String::lexical_compare)
    for path in paths {
      let expected = table[path]
      let key = (path, algorithm)
      try {
        let actual = match actuals.get(key) {
          Some(value) => value
          None => {
            let value = file_hash(root, path, algorithm)
            actuals[key] = value
            value
          }
        }
        guard actual == expected else { fail("digest mismatch") }
        report.fixity.passed[algorithm] = report.fixity.passed
          .get(algorithm)
          .unwrap_or(0) +
          1
      } catch {
        err => {
          report.fixity.failed[algorithm] = report.fixity.failed
            .get(algorithm)
            .unwrap_or(0) +
            1
          report.errors.push({
            code: "inventory.fixity",
            path,
            detail: err.to_string(),
            comparison: Some({
              inventory: name,
              algorithm,
              expected,
              actual: actuals.get(key),
            }),
            affected: primary_by_path
            .get(path)
            .map_or([], digest => current.references(digest)),
          })
        }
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
  let report : Checks = {
    errors,
    warnings,
    fixity: { passed: Map([]), failed: Map([]), skipped: [], },
  }
  let actuals = Map([])
  let primary_by_path = Map([])
  for digest, paths in inv.manifest {
    for path in paths {
      primary_by_path[path] = digest
    }
  }
  check_additional(
    root, inv, "inventory.json", inv, primary_by_path, actuals, report,
  )
  let mut previous_spec = "1.0"
  for version in inv.versions {
    try {
      previous_spec = check_history(
        root, inv, version, root_hash, previous_spec, report, actuals, primary_by_path,
      )
    } catch {
      err =>
        errors.push({
          code: "inventory.history",
          path: version + "/inventory.json",
          detail: err.to_string(),
          comparison: None,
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
            comparison: None,
            affected: inv.references(digest),
          })
      }
    }
  }
  check_content_tree(root, inv, report)
  report
}
