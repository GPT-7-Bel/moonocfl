///|
/// The JSON parser produces maps, which can mask a repeated key by replacing
/// its value. After syntax validation, every colon outside a string denotes
/// one object member. Count them before trusting the decoded structure.
/// Escaped spellings of the same key must not silently discard a file.
fn check_member_count(source : String, tree : Json) -> Unit raise {
  let mut count = 0
  let mut quoted = false
  let mut escaped = false
  for c in source {
    if escaped {
      escaped = false
    } else if c == '\\' && quoted {
      escaped = true
    } else if c == '"' {
      quoted = !quoted
    } else if c == ':' && !quoted {
      count += 1
    }
  }
  guard count == decoded_members(tree) else {
    fail("duplicate JSON key in inventory")
  }
}

///|
fn decoded_members(tree : Json) -> Int32 {
  let mut n = 0
  match tree {
    Object(obj) =>
      for item in obj.values() {
        n += 1 + decoded_members(item)
      }
    Array(items) =>
      for item in items {
        n += decoded_members(item)
      }
    _ => ()
  }
  n
}

///|
fn allowed_keys(
  obj : Map[String, Json],
  keys : Array[String],
  section : String,
) -> Unit raise {
  for key in obj.keys() {
    guard keys.contains(key) else {
      fail("unexpected key in " + section + ": " + key)
    }
  }
}
