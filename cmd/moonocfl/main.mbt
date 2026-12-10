///|
fn command(args : ArrayView[String]) -> Json raise {
  guard args.length() >= 2 else {
    fail(
      "usage: verify OBJECT | list OBJECT VERSION | diff OBJECT BEFORE AFTER | restore OBJECT VERSION NEW_DIR",
    )
  }
  let root = args[1]
  let inv = @ocfl.parse_inventory(read_text(root, "inventory.json"))
  match args {
    ["restore", _, v, dest] => restore(root, inv, v, dest)
    ["list", _, v] => Json(inv.list(v))
    ["diff", _, a, b] => {
      let changes : Array[Json] = inv
        .diff(a, b)
        .map(c => {
          "path": Json(c.path),
          "before": c.before.map_or(Json::null(), Json::string),
          "after": c.after.map_or(Json::null(), Json::string),
        })
      Json(changes)
    }
    ["verify", _] => {
      let report = inspect_object(root, inv)
      if !report.errors.is_empty() {
        set_exit(1)
      }
      {
        "id": Json(inv.id),
        "head": Json(inv.head),
        "algorithm": Json(inv.algorithm),
        "checks": Json(report),
      }
    }
    _ => fail("unknown command or wrong argument count")
  }
}

///|
fn main {
  println(command(@env.args()[2:]).stringify()) catch {
    err => {
      let report : Json = { "error": Json(err.to_string()) }
      println(report.stringify())
      set_exit(1)
    }
  }
}
