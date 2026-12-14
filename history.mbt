///|
/// A difference at a physical content path. Digests are normalized hex under
/// their respective inventories' algorithms. Future additions are excluded.
pub struct LocationChange {
  path : String
  issue : String
  historical : String?
  current : String?
} derive(ToJson, Eq)

///|
pub extend LocationChange with ToJson::{to_json}

///|
pub extend LocationChange with Eq::{equal, not_equal}

///|
/// Invert the manifest without collapsing multiple physical copies of a file.
pub fn Inventory::locations(self : Inventory) -> Map[String, String] {
  let locations = Map([])
  for digest, paths in self.manifest {
    for path in paths {
      locations[path] = digest
    }
  }
  locations
}

///|
/// Compare physical locations up to the prior head. A change of primary
/// algorithm requires rehashing on disk. This function checks names only
/// in that case. No filesystem data is read by the library.
pub fn Inventory::location_changes(
  self : Inventory,
  prior : Inventory,
) -> Array[LocationChange] raise {
  guard prior.id == self.id &&
    prior.content_directory_declared == self.content_directory_declared &&
    prior.content_directory == self.content_directory &&
    prior.versions.length() <= self.versions.length() else {
    fail("incompatible inventory identity, directory or version count")
  }
  let visible = Map([])
  for i, version in prior.versions {
    guard self.versions[i] == version else {
      fail("different version sequence at " + version)
    }
    visible[version] = true
  }
  let now = self.locations()
  let old = prior.locations()
  let changes : Array[LocationChange] = []
  for path, digest in now {
    let version = path.split("/").next().unwrap().to_owned()
    if !visible.contains(version) {
      continue
    }
    match old.get(path) {
      None =>
        changes.push({
          path,
          issue: "missing_from_history",
          historical: None,
          current: Some(digest),
        })
      Some(h) =>
        if prior.algorithm == self.algorithm && h != digest {
          changes.push({
            path,
            issue: "reassigned_digest",
            historical: Some(h),
            current: Some(digest),
          })
        }
    }
  }
  for path, digest in old {
    if !now.contains(path) {
      changes.push({
        path,
        issue: "missing_from_root",
        historical: Some(digest),
        current: None,
      })
    }
  }
  changes.sort_by((a, b) => String::lexical_compare(a.path, b.path))
  changes
}
