///|
/// Original version values. Keep the exact timestamp and distinguish an
/// omitted optional key from an empty message when checking OCFL W011.
pub struct VersionMetadata {
  created : String
  message : String?
  user : Json?
} derive(Eq, ToJson)

///|
fn decimal(s : String, pos : Int32, width : Int32) -> Int32 {
  if pos + width > s.length() {
    return -1
  }
  let mut value = 0
  for i in pos..<(pos + width) {
    let d = s[i].to_int() - 48
    if d < 0 || d > 9 {
      return -1
    }
    value = value * 10 + d
  }
  value
}

///|
/// RFC 3339 full date and full time. Keep the offset for literal comparison.
/// Permit a leap second at the end of the UTC day without a leap-second table.
fn valid_created(s : String) -> Bool {
  let n = s.length()
  guard n >= 20 &&
    s[4] == '-' &&
    s[7] == '-' &&
    (s[10] == 'T' || s[10] == 't') &&
    s[13] == ':' &&
    s[16] == ':' else {
    return false
  }
  let year = decimal(s, 0, 4)
  let month = decimal(s, 5, 2)
  let day = decimal(s, 8, 2)
  let h = decimal(s, 11, 2)
  let m = decimal(s, 14, 2)
  let sec = decimal(s, 17, 2)
  guard year >= 0 &&
    month >= 1 &&
    month <= 12 &&
    day >= 1 &&
    h >= 0 &&
    h <= 23 &&
    m >= 0 &&
    m <= 59 &&
    sec >= 0 &&
    sec <= 60 else {
    return false
  }
  let max_day = match month {
    2 =>
      if year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) {
        29
      } else {
        28
      }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
  guard day <= max_day else { return false }
  let mut i = 19
  if s[i] == '.' {
    i += 1
    let start = i
    while i < n && s[i] >= '0' && s[i] <= '9' {
      i += 1
    }
    guard i > start else { return false }
  }
  let offset = if i + 1 == n && (s[i] == 'Z' || s[i] == 'z') {
    0
  } else {
    guard i + 6 == n && (s[i] == '+' || s[i] == '-') && s[i + 3] == ':' else {
      return false
    }
    let hours = decimal(s, i + 1, 2)
    let minutes = decimal(s, i + 4, 2)
    guard hours >= 0 && hours <= 23 && minutes >= 0 && minutes <= 59 else {
      return false
    }
    (hours * 60 + minutes) * (if s[i] == '-' { -1 } else { 1 })
  }
  sec < 60 || (h * 60 + m - offset + 1440) % 1440 == 1439
}

///|
fn parse_metadata(
  block : Map[String, Json],
  version : String,
) -> VersionMetadata raise {
  let created = field_string(block, "created")
  guard valid_created(created) else {
    fail(version + ": invalid RFC 3339 created timestamp")
  }
  let message = match block.get("message") {
    None => None
    Some(String(text)) => Some(text)
    _ => fail(version + ": message must be text")
  }
  let user = block.get("user")
  if user is Some(value) {
    guard value is Object(agent) &&
      agent.get("name") is Some(String(name)) &&
      name != "" else {
      fail(version + ": user must have a name")
    }
    if agent.get("address") is Some(address) {
      guard address is String(_) else {
        fail(version + ": user address must be text")
      }
    }
  }
  { created, message, user, }
}

///|
/// Return differing OCFL fields in a fixed order, without exposing the
/// contributor's name, address or free-form message in an audit log.
pub fn VersionMetadata::changed_fields(
  self : VersionMetadata,
  other : VersionMetadata,
) -> Array[String] {
  let fields = []
  if self.created != other.created {
    fields.push("created")
  }
  if self.message != other.message {
    fields.push("message")
  }
  if self.user != other.user {
    fields.push("user")
  }
  fields
}
