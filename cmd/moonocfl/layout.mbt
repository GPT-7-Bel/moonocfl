///|
fn children(dir : String) -> Array[(String, String)] raise {
  let entries : Array[(String, String)] = @json.from_json(
    @json.parse(checked(directory_items(dir))),
  )
  entries.sort_by((a, b) => String::lexical_compare(a.0, b.0))
  entries
}

///|
fn Checks::layout_error(
  self : Checks,
  code : String,
  path : String,
  detail : String,
) -> Unit {
  self.errors.push({ code, path, detail, affected: [], comparison: None, })
}

///|
/// Check the envelope only. The registered behavior of an extension and
/// the contents of log files are not interpreted by the object reader.
fn inspect_layout(
  root : String,
  inv : @ocfl.Inventory,
  report : Checks,
) -> Unit raise {
  for entry in children(root) {
    let (name, kind) = entry
    if name == "inventory.json" ||
      name == "inventory.json." + inv.algorithm ||
      name == "0=ocfl_object_1.1" {
      if kind != "file" {
        report.layout_error("layout.root", name, "expected a file")
      }
    } else if inv.states.contains(name) ||
      name == "extensions" ||
      name == "logs" {
      if kind != "directory" {
        report.layout_error("layout.root", name, "expected a directory")
      } else if name == "extensions" {
        let dir = checked(checked_kind(root, name, false, true))
        for child in children(dir) {
          let path = name + "/" + child.0
          if child.1 != "directory" {
            report.layout_error(
              "layout.extension", path, "E067 only extension directories are allowed",
            )
          } else if !numbered_extension(child.0) {
            report.warnings.push(
              "W013 extension lacks a numbered name: " + path,
            )
          }
        }
      }
    } else {
      report.layout_error(
        "layout.root", name, "E001 entry outside the declared object layout",
      )
    }
  }
}

///|
fn numbered_extension(name : String) -> Bool {
  guard name.length() > 5 && name[4] == '-' else { return false }
  for i in 0..<4 {
    if name[i] < '0' || name[i] > '9' {
      return false
    }
  }
  true
}

///|
fn inspect_version(
  root : String,
  version : String,
  content : String,
  algorithm : String?,
  report : Checks,
) -> Unit raise {
  let dir = checked(checked_kind(root, version, false, true))
  for entry in children(dir) {
    let (name, kind) = entry
    let path = version + "/" + name
    if kind == "directory" {
      // Extra directories are discouraged but must not be read as payload.
      if name != content {
        report.warnings.push("W002 ignored non-content directory: " + path)
      }
    } else if kind != "file" ||
      !(name == "inventory.json" ||
      algorithm.map_or(false, a => name == "inventory.json." + a)) {
      report.layout_error("layout.version", path, "unexpected version entry")
    }
  }
}

///|
/// A conservative check for a URI scheme. No network lookups are made.
fn uri_shape(value : String) -> Bool {
  let mut first = true
  for c in value {
    let alpha = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
    if c == ':' {
      return !first &&
        !value.contains(" ") &&
        !value.contains("\n") &&
        !value.contains("\t")
    }
    if !alpha &&
      (first || !((c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.')) {
      return false
    }
    first = false
  }
  false
}

///|
fn inventory_advice(inv : @ocfl.Inventory, report : Checks) -> Unit {
  if inv.head.has_prefix("v0") {
    report.warnings.push("W001 zero-padded versions")
  }
  if inv.algorithm == "sha256" {
    report.warnings.push("W004 inventory.json uses SHA-256")
  }
  if !uri_shape(inv.id) {
    report.warnings.push("W005 object id has no URI scheme")
  }
  for v in inv.versions {
    let meta = inv.metadata[v]
    if meta.message is None || meta.user is None {
      report.warnings.push("W007 " + v + " missing message or user")
    }
    if meta.user is Some(Object(user)) {
      if user.get("address") is Some(String(addr)) {
        if !uri_shape(addr) {
          report.warnings.push("W009 " + v + " user address has no URI scheme")
        }
      } else {
        report.warnings.push("W008 " + v + " user address absent")
      }
    }
  }
}
