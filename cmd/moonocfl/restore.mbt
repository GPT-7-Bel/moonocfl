///|
extern "js" fn new_directory(root : String, dest : String) -> String =
  #| (root,dest) => {
  #|   try {
  #|     const fs=process.getBuiltinModule('fs'), p=process.getBuiltinModule('path');
  #|     const abs=p.resolve(dest), parent=fs.realpathSync(p.dirname(abs));
  #|     const directory=p.join(parent,p.basename(abs));
  #|     const rel=p.relative(fs.realpathSync(root),directory);
  #|     if (!(rel === '..' || rel.startsWith('..'+p.sep) || p.isAbsolute(rel))) throw Error('destination inside source object');
  #|     fs.mkdirSync(directory,{mode:0o700});
  #|     return '+'+directory;
  #|   } catch(e) { return '-'+e.message; }
  #| }

///|
extern "js" fn copy_new(
  source : String,
  dest : String,
  logical : String,
) -> String =
  #| (source,dest,logical) => {
  #|   try {
  #|     const fs=process.getBuiltinModule('fs'), p=process.getBuiltinModule('path');
  #|     const names=logical.split('/');
  #|     let current=dest;
  #|     for (const [i,name] of names.entries()) {
  #|       if (!name || name === '.' || name === '..' || (process.platform === 'win32' &&
  #|           (/[<>:"\\|?*\x00-\x1f]|[. ]$/.test(name) || /^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)/i.test(name)))) throw Error('unrepresentable logical name: '+logical);
  #|       const parent=current; current=p.join(parent,name);
  #|       if(i+1===names.length) {
  #|         fs.copyFileSync(source,current,fs.constants.COPYFILE_EXCL);
  #|       } else {
  #|         const existing=fs.lstatSync(current,{throwIfNoEntry:false});
  #|         if(!existing) fs.mkdirSync(current,{mode:0o700});
  #|         else if(!existing.isDirectory() || !fs.readdirSync(parent).includes(name)) throw Error('directory spelling collision: '+logical);
  #|       }
  #|     }
  #|     return '+'+current;
  #|   } catch(e) { return '-'+e.message; }
  #| }

///|
extern "js" fn discard_owned_output(directory : String) -> String =
  #| directory => {
  #|   try { process.getBuiltinModule('fs').rmSync(directory,{recursive:true}); return '+'; }
  #|   catch(e) { return '-'+e.message; }
  #| }

///|
fn restore(
  root : String,
  inv : @ocfl.Inventory,
  version : String,
  dest : String,
) -> Json raise {
  let entries = inv.list(version)
  let report = inspect_object(root, inv)
  if !report.errors.is_empty() {
    set_exit(1)
    return { "restored": 0, "checks": Json(report) }
  }
  let directory = checked(new_directory(root, dest))
  try {
    for entry in entries {
      let source = locate(root, inv.manifest[entry.digest][0])
      let output = checked(copy_new(source, directory, entry.path))
      guard checked(hash_host(output, inv.algorithm)) == entry.digest else {
        fail("restored bytes differ: " + entry.path)
      }
    }
  } catch {
    err => {
      ignore(checked(discard_owned_output(directory)))
      raise err
    }
  }
  {
    "version": Json(version),
    "restored": Json(entries.length()),
    "warnings": Json(report.warnings),
  }
}
