///|
fn sample(head : String, path : String) -> String {
  let digest = "a".repeat(64)
  (
    $|{"id":"urn:test:sample","type":"https://ocfl.io/1.1/spec/#inventory","digestAlgorithm":"sha256","head":"\{head}","manifest":{"\{digest}":["\{head}/content/blob"]},"versions":{"\{head}":{"created":"2026-01-01T00:00:00Z","state":{"\{digest.to_upper()}":["\{path}","nested/copy"]}}}}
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
    let result = try? @moonocfl.parse_inventory(sample("v1", path))
    assert_true(result is Err(_))
  }
}

///|
test "version numbering starts at one" {
  for version in ["v0", "v-1", "v2", "v00", "0"] {
    let result = try? @moonocfl.parse_inventory(sample(version, "ok"))
    assert_true(result is Err(_))
  }
}
