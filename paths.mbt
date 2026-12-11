///|
/// OCFL path components are separated by slash. Platform restrictions apply
/// separately when a logical name is materialized on a particular filesystem.
pub fn valid_path(path : String) -> Bool {
  for part in path.split("/") {
    if part == "" || part == "." || part == ".." || part.contains_char('\u0000') {
      return false
    }
  }
  true
}

///|
fn version_number(name : String) -> Int32 raise {
  guard name.has_prefix("v") && name.length() >= 2 else {
    fail("invalid version: " + name)
  }
  let mut n = 0
  for i = 1; i < name.length(); i = i + 1 {
    let digit = name[i].to_int() - 48
    guard digit >= 0 && digit <= 9 && n <= (2147483647 - digit) / 10 else {
      fail("invalid version: " + name)
    }
    n = n * 10 + digit
  }
  guard n > 0 else { fail("version must be positive") }
  n
}

///|
fn digest_length(algorithm : String) -> Int32 {
  match algorithm {
    "md5" => 32
    "sha1" => 40
    "sha256" => 64
    "sha512" | "blake2b-512" => 128
    _ => 0
  }
}

///|
fn normalize_digest(value : String, algorithm : String) -> String raise {
  let length = digest_length(algorithm)
  let lower = value.to_lower()
  guard lower.length() == length else { fail("wrong digest length: " + value) }
  for c in lower {
    guard ('0' <= c && c <= '9') || ('a' <= c && c <= 'f') else {
      fail("invalid hex digest")
    }
  }
  lower
}

///|
fn check_collisions(paths : Map[String, String]) -> Unit raise {
  for path in paths.keys() {
    let mut parent = ""
    for part in path.split("/") {
      if parent != "" {
        guard !paths.contains(parent) else {
          fail("file used as directory: " + parent)
        }
        parent = parent + "/"
      }
      parent = parent + part.to_owned()
    }
  }
}
