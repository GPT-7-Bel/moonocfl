///|
extern "js" fn directory_items(directory : String) -> String =
  #| directory => {
  #|   try {
  #|     const items=process.getBuiltinModule('fs').readdirSync(directory,{withFileTypes:true});
  #|     return '+'+JSON.stringify(items.map(e=>[e.name, e.isFile()?'file':e.isDirectory()?'directory':'special']));
  #|   } catch(e) { return '-'+e.message; }
  #| }

///|
fn check_content_tree(
  root : String,
  inv : @ocfl.Inventory,
  report : Checks,
) -> Unit raise {
  let known = Map([])
  for paths in inv.manifest.values() {
    for p in paths {
      known[p] = true
    }
  }
  for v in inv.versions {
    let base = v + "/" + inv.content_directory
    let start = checked(checked_kind(root, base, true, true))
    if start == "" {
      continue
    }
    let pending = [(base, start)]
    while pending.pop() is Some((relative, directory)) {
      let entries : Array[(String, String)] = @json.from_json(
        @json.parse(checked(directory_items(directory))),
      )
      if entries.is_empty() {
        if relative == base {
          report.warnings.push("empty content directory: " + relative)
        } else {
          report.errors.push({
            code: "content.empty_directory",
            path: relative,
            detail: "empty nested directory",
            comparison: None,
            affected: [],
          })
        }
      }
      for item in entries {
        let (name, kind) = item
        let path = relative + "/" + name
        if kind == "directory" {
          pending.push((path, checked(checked_kind(root, path, false, true))))
        } else if kind != "file" || !known.contains(path) {
          report.errors.push({
            code: "content.unexpected",
            path,
            detail: "unexpected " + kind + " in designated content directory",
            comparison: None,
            affected: [],
          })
        }
      }
    }
  }
}
