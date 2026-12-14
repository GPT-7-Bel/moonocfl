///|
/// Every check operates on a single read-only snapshot. Share a hash only
/// when both the physical path and the algorithm match.
fn measured(
  root : String,
  path : String,
  algorithm : String,
  actuals : Map[(String, String), String],
) -> String raise {
  let key = (path, algorithm)
  if actuals.get(key) is Some(value) {
    return value
  }
  let actual = file_hash(root, path, algorithm)
  actuals[key] = actual
  actual
}

///|
fn compare_locations(
  root : String,
  inv : @ocfl.Inventory,
  old : @ocfl.Inventory,
  name : String,
  actuals : Map[(String, String), String],
  report : Checks,
) -> Unit raise {
  for change in inv.location_changes(old) {
    let affected = match change.current {
      Some(digest) => inv.references(digest)
      None => old.references(change.historical.unwrap())
    }
    report.errors.push({
      code: "history.location",
      path: change.path,
      detail: name + ": " + change.issue,
      affected,
      comparison: None,
    })
  }
  // Matching primary algorithms are checked against root fixity once. A
  // migration requires checking every historical copy under its own hash.
  if old.algorithm != inv.algorithm {
    let locations = old.locations()
    let paths = locations.keys().collect()
    paths.sort_by(String::lexical_compare)
    for path in paths {
      let expected = locations[path]
      try {
        guard measured(root, path, old.algorithm, actuals) == expected else {
          fail("historical digest mismatch")
        }
      } catch {
        err =>
          report.errors.push({
            code: "history.fixity",
            path,
            detail: name + ": " + err.to_string(),
            comparison: Some({
              inventory: name,
              algorithm: old.algorithm,
              expected,
              actual: actuals.get((path, old.algorithm)),
            }),
            affected: old.references(expected),
          })
      }
    }
  }
}

///|
/// Match logical state using physical identity across algorithm changes.
/// All paths and their per-algorithm bytes are independently checked above.
fn compare_states(
  inv : @ocfl.Inventory,
  old : @ocfl.Inventory,
  primary_by_path : Map[String, String],
  name : String,
  report : Checks,
) -> Unit raise {
  for v in old.versions {
    for field in old.metadata[v].changed_fields(inv.metadata[v]) {
      report.warnings.push(
        "W011 " + name + " versions/" + v + "/" + field + " differs from root",
      )
    }
    let previous = old.states[v]
    let current = inv.states[v]
    guard previous.length() == current.length() else {
      fail("historical path count differs: " + v)
    }
    let names = previous.keys().collect()
    names.sort_by(String::lexical_compare)
    for path in names {
      guard current.get(path) is Some(now) else {
        fail("historical path differs: " + v + "/" + path)
      }
      let before = previous[path]
      let same = if old.algorithm == inv.algorithm {
        before == now
      } else {
        old.manifest[before].all(loc => primary_by_path.get(loc) == Some(now))
      }
      guard same else {
        fail("historical logical content differs: " + v + "/" + path)
      }
    }
  }
}
