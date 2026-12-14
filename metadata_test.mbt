///|
fn dated(time : String, more : String) -> @moonocfl.VersionMetadata raise {
  let text =
    $|{"id":"urn:demo","type":"https://ocfl.io/1.1/spec/#inventory","digestAlgorithm":"sha512","head":"v1","manifest":{},"versions":{"v1":{"created":"\{time}","state":{}\{more}}}}
  @moonocfl.parse_inventory(text).metadata["v1"]
}

///|
test "dates require a real calendar day, seconds and an explicit offset" {
  for
    time in [
      "2000-02-29T00:00:00Z", "2024-02-29t13:10:32.500-00:30", "2017-01-01T07:59:60+08:00",
    ] {
    assert_eq(dated(time, "").created, time)
  }
  for
    time in [
      "1900-02-29T00:00:00Z", "2023-04-31T00:00:00Z", "2025-01-02T12:10Z", "2025-01-02T12:10:00",
      "2025-01-02T12:10:00.Z", "2025-01-02T12:10:00+12:60", "2025-01-02T12:10:60Z",
    ] {
    let rejected = try {
      ignore(dated(time, ""))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}

///|
test "metadata comparisons ignore key order and detect an added empty message" {
  let t = "2025-01-02T12:10:00Z"
  let a = dated(t, ",\"user\":{\"name\":\"A\",\"address\":\"urn:a\"}")
  let b = dated(t, ",\"user\":{\"address\":\"urn:a\",\"name\":\"A\"}")
  assert_eq(a.changed_fields(b), [])
  let c = dated("2025-01-02T12:11:00Z", ",\"message\":\"\"")
  assert_eq(a.changed_fields(c), ["created", "message", "user"])
  for
    extra in [
      ",\"user\":{}", ",\"user\":{\"name\":\"A\",\"address\":3}", ",\"message\":false",
    ] {
    let rejected = try {
      ignore(dated(t, extra))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}

///|
test "duplicate keys cannot overwrite a state, even with escaped spelling" {
  let t = "2020-01-03T12:00:00Z"
  let extra =
    #|,"message":"a colon: a quote \" and a slash \\"
  assert_true(dated(t, extra).message is Some(_))
  for
    fields in [
      ",\"state\":{}", ",\"\\u0073tate\":{}", ",\"message\":\"A\",\"message\":\"B\"",
      ",\"user\":{\"name\":\"A\",\"name\":\"B\"}", ",\"custom\":123", ",\"user\":{\"name\":\"A\",\"custom\":true}",
    ] {
    let rejected = try {
      ignore(dated(t, fields))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}
