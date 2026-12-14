///|
fn sample(head : String, path : String) -> String {
  let digest = "aB".repeat(32)
  (
    $|{"id":"urn:test:sample","type":"https://ocfl.io/1.1/spec/#inventory","digestAlgorithm":"sha256","head":"\{head}","manifest":{"\{digest}":["\{head}/content/blob"]},"versions":{"\{head}":{"created":"2026-01-01T00:00:00Z","state":{"\{digest}":["\{path}","nested/copy"]}}}}
  )
}

///|
test "logical aliases and mixed-case digests survive a padded version" {
  let inv = @moonocfl.parse_inventory(sample("v001", "original"))
  let entries = inv.list("v001")
  assert_eq(entries.length(), 2)
  assert_eq(entries[0].path, "nested/copy")
  assert_eq(entries[1].path, "original")
  assert_eq(entries[0].digest, entries[1].digest)
  assert_eq(inv.references(entries[0].digest).length(), 2)
  assert_eq(inv.diff("v001", "v001").length(), 0)
}

///|
test "ambiguous, duplicate and parent-relative names fail" {
  for
    path in ["../outside", "/abs", "a//b", "nested", "nested/copy", "./x", "a/"] {
    let rejected = try {
      ignore(@moonocfl.parse_inventory(sample("v1", path)))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}

///|
test "version numbering starts at one" {
  for version in ["v0", "v-1", "v2", "v00", "0"] {
    let rejected = try {
      ignore(@moonocfl.parse_inventory(sample(version, "ok")))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}

///|
test "a mixed case key is valid only with the same spelling in state" {
  let text = sample("v1", "a")
  let mismatch = text.replace(
    old="aB".repeat(32) + "\":[\"a\"",
    new="ab".repeat(32) + "\":[\"a\"",
  )
  assert_true(mismatch != text)
  let failed = try {
    ignore(@moonocfl.parse_inventory(mismatch))
    false
  } catch {
    _ => true
  }
  assert_true(failed)
  let inv = @moonocfl.parse_inventory(text)
  assert_eq(inv.list("v1")[0].digest, "ab".repeat(32))
  assert_eq(inv.references("AB".repeat(32)).length(), 2)
}

///|
test "the first zero in a padded version cannot be consumed by rollover" {
  let blocks = []
  for i in 1..<=10 {
    let version = if i == 10 { "v10" } else { "v0" + i.to_string() }
    blocks.push(
      "\"" + version + "\":{\"created\":\"2026-01-01T00:00:00Z\",\"state\":{}}",
    )
  }
  let text =
    $|{"id":"urn:pad","type":"https://ocfl.io/1.1/spec/#inventory","digestAlgorithm":"sha512","head":"v10","manifest":{},"versions":{\{blocks.join(",")}}}
  let failed = try {
    ignore(@moonocfl.parse_inventory(text))
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}
