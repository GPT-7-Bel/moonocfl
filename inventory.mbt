///|
/// A read-only snapshot of the inventory's primary manifest and version states.
pub struct Inventory {
  id : String
  head : String
  algorithm : String
  specification : String
  fixity : Map[String, Map[String, String]]
  unsupported_fixity : Array[String]
  content_directory : String
  content_directory_declared : Bool
  manifest : Map[String, Array[String]]
  versions : Array[String]
  metadata : Map[String, VersionMetadata]
  states : Map[String, Map[String, String]]
}

///|
fn field_string(obj : Map[String, Json], name : String) -> String raise {
  guard obj.get(name) is Some(String(s)) && s != "" else {
    fail("missing or invalid text field: " + name)
  }
  s
}

///|
fn field_object(
  obj : Map[String, Json],
  name : String,
) -> Map[String, Json] raise {
  guard obj.get(name) is Some(Object(values)) else {
    fail("missing object: " + name)
  }
  values
}

///|
fn path_table(
  obj : Map[String, Json],
  algorithm : String,
) -> Map[String, String] raise {
  let paths = Map([])
  let seen = Map([])
  for key, value in obj {
    let digest = normalize_digest(key, algorithm)
    guard !seen.contains(digest) else { fail("duplicate digest key: " + key) }
    seen[digest] = true
    guard value is Array(items) && !items.is_empty() else {
      fail("expected a list of paths")
    }
    for item in items {
      guard item is String(path) && valid_path(path) else {
        fail("invalid path")
      }
      guard !paths.contains(path) else { fail("duplicate path: " + path) }
      paths[path] = digest
    }
  }
  check_collisions(paths)
  paths
}

///|
/// Read an OCFL 1.1 inventory and resolve every version's logical names to
/// normalized content digests. Fails on inconsistent manifest/state references.
pub fn parse_inventory(text : String) -> Inventory raise {
  read_inventory(text, historical=false)
}

///|
/// Parse a version-directory inventory inside a 1.1 object. The caller checks
/// the nondecreasing specification sequence and the root/head equality.
pub fn parse_version_inventory(text : String) -> Inventory raise {
  read_inventory(text, historical=true)
}

///|
fn read_inventory(text : String, historical~ : Bool) -> Inventory raise {
  let tree = @json.parse(text)
  check_member_count(text, tree)
  guard tree is Object(obj) else { fail("inventory must be a JSON object") }
  let specification = match field_string(obj, "type") {
    "https://ocfl.io/1.1/spec/#inventory" => "1.1"
    "https://ocfl.io/1.0/spec/#inventory" if historical => "1.0"
    other => fail("unsupported inventory type in this context: " + other)
  }
  if specification == "1.1" {
    allowed_keys(
      obj,
      [
        "id", "type", "head", "digestAlgorithm", "contentDirectory", "manifest",
        "versions", "fixity",
      ],
      "inventory",
    )
  }
  let id = field_string(obj, "id")
  let head = field_string(obj, "head")
  let algorithm = field_string(obj, "digestAlgorithm")
  guard algorithm == "sha256" || algorithm == "sha512" else {
    fail("unsupported primary digest: " + algorithm)
  }
  let content_directory = if obj.contains("contentDirectory") {
    field_string(obj, "contentDirectory")
  } else {
    "content"
  }
  guard valid_path(content_directory) && !content_directory.contains("/") else {
    fail("invalid contentDirectory")
  }
  let blocks = field_object(obj, "versions")
  let count = version_number(head)
  guard blocks.length() == count && blocks.contains(head) else {
    fail("version count inconsistent with head")
  }
  let sequence = Array::make(count, "")
  let mut width = 0
  for name in blocks.keys() {
    let n = version_number(name)
    guard n <= count && sequence[n - 1] == "" else {
      fail("version gap or duplicate number: " + name)
    }
    if n == 1 && name != "v1" {
      width = name.length()
    }
    sequence[n - 1] = name
  }
  for i, name in sequence {
    guard (width > 0 && name.length() == width && name.has_prefix("v0")) ||
      (width == 0 && name == "v" + (i + 1).to_string()) else {
      fail("inconsistent version padding: " + name)
    }
  }
  let manifest : Map[String, Array[String]] = Map([])
  let earliest : Map[String, Int32] = Map([])
  let raw_manifest = field_object(obj, "manifest")
  let locations = path_table(raw_manifest, algorithm)
  let fixity = Map([])
  let unsupported_fixity = []
  if obj.contains("fixity") {
    let blocks = field_object(obj, "fixity")
    for name in blocks.keys() {
      if digest_length(name) == 0 {
        unsupported_fixity.push(name)
        continue
      }
      let entries = path_table(field_object(blocks, name), name)
      for path in entries.keys() {
        guard locations.contains(path) else {
          fail("fixity path absent from manifest: " + name + " " + path)
        }
      }
      fixity[name] = entries
    }
    unsupported_fixity.sort_by(String::lexical_compare)
  }
  for path, digest in locations {
    let parts = path.split("/").collect()
    guard parts.length() >= 3 &&
      blocks.contains(parts[0].to_owned()) &&
      parts[1] == content_directory else {
      fail("invalid manifest location: " + path)
    }
    let n = version_number(parts[0].to_owned())
    if earliest.get(digest).map_or(true, old => n < old) {
      earliest[digest] = n
    }
    match manifest.get(digest) {
      None => manifest[digest] = [path]
      Some(locations) => locations.push(path)
    }
  }
  for locations in manifest.values() {
    locations.sort_by(String::lexical_compare)
  }
  let metadata = Map([])
  let states = Map([])
  let used = Map([])
  for i, name in sequence {
    guard blocks.get(name) is Some(Object(block)) else {
      fail("invalid version block: " + name)
    }
    if specification == "1.1" {
      allowed_keys(block, ["created", "state", "message", "user"], name)
      if block.get("user") is Some(Object(agent)) {
        allowed_keys(agent, ["name", "address"], name + "/user")
      }
    }
    metadata[name] = parse_metadata(block, name)
    let raw_state = field_object(block, "state")
    // E050 is an exact JSON key reference. Normalize hex only after the
    // reference has been checked in the inventory's original spelling.
    for key in raw_state.keys() {
      guard raw_manifest.contains(key) else {
        fail(name + ": state digest has no exact manifest key: " + key)
      }
    }
    let state = path_table(raw_state, algorithm)
    for digest in state.values() {
      guard earliest.get(digest) is Some(first) && first <= i + 1 else {
        fail(name + " references absent or future content: " + digest)
      }
      used[digest] = true
    }
    states[name] = state
  }
  guard used.length() == manifest.length() else {
    fail("manifest has unreferenced content")
  }
  {
    id,
    specification,
    fixity,
    unsupported_fixity,
    head,
    algorithm,
    content_directory,
    content_directory_declared: obj.contains("contentDirectory"),
    manifest,
    versions: sequence,
    metadata,
    states,
  }
}
