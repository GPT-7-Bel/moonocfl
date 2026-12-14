///|
fn location_sample(
  paths : String,
  algorithm : String,
  count : Int32,
) -> @moonocfl.Inventory raise {
  let digest = "b".repeat(count)
  let text =
    $|{"id":"urn:x","type":"https://ocfl.io/1.1/spec/#inventory","digestAlgorithm":"\{algorithm}","head":"v1","manifest":{"\{digest}":[\{paths}]},"versions":{"v1":{"created":"2026-01-01T08:01:00Z","state":{"\{digest}":["file","second"]}}}}
  @moonocfl.parse_inventory(text)
}

///|
test "physical copies are audited separately even when logical aliases agree" {
  let root = location_sample("\"v1/content/a\",\"v1/content/b\"", "sha256", 64)
  let old = location_sample("\"v1/content/b\",\"v1/content/c\"", "sha256", 64)
  let changes = root.location_changes(old)
  assert_eq(changes.map(c => c.path), ["v1/content/a", "v1/content/c"])
  assert_eq(changes.map(c => c.issue), [
    "missing_from_history", "missing_from_root",
  ])
  assert_true(changes[0].historical is None)
  assert_eq(changes[1].historical.unwrap(), "b".repeat(64))
  let migrated = location_sample(
    "\"v1/content/b\",\"v1/content/a\"", "sha512", 128,
  )
  assert_true(root.location_changes(migrated).is_empty())
  assert_eq(root.locations().length(), 2)
}

///|
test "the earlier view excludes later physical copies of an existing digest" {
  let d = "b".repeat(64)
  let text =
    $|{"id":"urn:x","type":"https://ocfl.io/1.1/spec/#inventory","digestAlgorithm":"sha256","head":"v2","manifest":{"\{d}":["v2/content/dup","v1/content/a"]},"versions":{"v2":{"created":"2026-01-02T00:00:00Z","state":{}},"v1":{"created":"2026-01-01T08:01:00Z","state":{"\{d}":["file","second"]}}}}
  let inv = @moonocfl.parse_inventory(text)
  let prior = location_sample("\"v1/content/a\"", "sha256", 64)
  assert_true(inv.location_changes(prior).is_empty())
  assert_true(inv.list("v2").is_empty())
}
