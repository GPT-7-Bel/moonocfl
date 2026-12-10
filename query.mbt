///|
pub struct Entry {
  path : String
  digest : String
} derive(ToJson, Eq)

///|
pub struct Change {
  path : String
  before : String?
  after : String?
} derive(ToJson, Eq)

///|
pub struct Use {
  version : String
  path : String
} derive(ToJson, Eq)

///|
fn Inventory::state(
  self : Inventory,
  version : String,
) -> Map[String, String] raise {
  guard self.states.get(version) is Some(state) else {
    fail("unknown version: " + version)
  }
  state
}

///|
/// List every logical path, including aliases for the same content.
pub fn Inventory::list(
  self : Inventory,
  version : String,
) -> Array[Entry] raise {
  let state = self.state(version)
  let names = state.keys().collect()
  names.sort_by(String::lexical_compare)
  names.map(path => { path, digest: state[path], })
}

///|
/// Compare by logical path. A moved file is a deletion and an addition.
pub fn Inventory::diff(
  self : Inventory,
  before : String,
  after : String,
) -> Array[Change] raise {
  let lhs = self.state(before)
  let rhs = self.state(after)
  let names = lhs.keys().collect()
  for path in rhs.keys() {
    if !lhs.contains(path) {
      names.push(path)
    }
  }
  names.sort_by(String::lexical_compare)
  let result = []
  for path in names {
    let old = lhs.get(path)
    let new_value = rhs.get(path)
    if old != new_value {
      result.push({ path, before: old, after: new_value, })
    }
  }
  result
}

///|
/// Locate version/path references to a lost or damaged manifest digest.
pub fn Inventory::references(self : Inventory, digest : String) -> Array[Use] {
  let result = []
  let key = digest.to_lower()
  for version in self.versions {
    let state = self.states[version]
    let names = state.keys().filter(p => state[p] == key).collect()
    names.sort_by(String::lexical_compare)
    for path in names {
      result.push({ version, path, })
    }
  }
  result
}
