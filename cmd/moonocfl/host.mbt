///|
/// Reject links and special files before reading object-controlled paths.
/// All paths below the supplied directory must round-trip on the host.
extern "js" fn checked_kind(
  root : String,
  relative : String,
  optional : Bool,
  directory : Bool,
) -> String =
  #| (root, relative, optional, directory) => {
  #|   try {
  #|     const fs = process.getBuiltinModule('fs'), path = process.getBuiltinModule('path');
  #|     if (!fs.lstatSync(root).isDirectory()) throw Error('object root must be a directory');
  #|     let current = fs.realpathSync(root);
  #|     const parts = relative.split('/');
  #|     for (let i = 0; i < parts.length; i++) {
  #|       const part = parts[i];
  #|       if (!part || part === '.' || part === '..' || (process.platform === 'win32' &&
  #|         (/[<>:"\\|?*\x00-\x1f]|[. ]$/.test(part) || /^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)/i.test(part)))) throw Error('unrepresentable path: ' + relative);
  #|       current = path.join(current, part);
  #|       const st = fs.lstatSync(current, {throwIfNoEntry:false});
  #|       if (!st && optional && i === parts.length - 1) return '+';
  #|       if (!st || !(i === parts.length - 1 && !directory ? st.isFile() : st.isDirectory())) throw Error('missing or unexpected file type: ' + relative);
  #|     }
  #|     return '+' + current;
  #|   } catch (e) { return '-' + e.message; }
  #| }

///|
extern "js" fn read_text_host(path : String) -> String =
  #| path => { try { return '+' + new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(process.getBuiltinModule('fs').readFileSync(path)); } catch(e) { return '-' + e.message; } }

///|
/// Bound memory use independently of the size of an archived file.
extern "js" fn hash_host(path : String, algorithm : String) -> String =
  #| (path, algorithm) => {
  #|   try {
  #|     const fs = process.getBuiltinModule('fs'), h = process.getBuiltinModule('crypto').createHash(algorithm === 'blake2b-512' ? 'blake2b512' : algorithm);
  #|     const fd = fs.openSync(path, 'r'), chunk = Buffer.alloc(65536);
  #|     try { for (let n; (n=fs.readSync(fd,chunk,0,chunk.length,null)) > 0;) h.update(chunk.subarray(0,n)); }
  #|     finally { fs.closeSync(fd); }
  #|     return '+' + h.digest('hex');
  #|   } catch(e) { return '-' + e.message; }
  #| }

///|
fn checked(result : String) -> String raise {
  let value = result[1:].to_owned()
  if result.has_prefix("-") {
    fail(value)
  }
  value
}

///|
fn locate(root : String, relative : String) -> String raise {
  checked(checked_kind(root, relative, false, false))
}

///|
fn read_text(root : String, relative : String) -> String raise {
  checked(read_text_host(locate(root, relative)))
}

///|
fn file_hash(
  root : String,
  relative : String,
  algorithm : String,
) -> String raise {
  checked(hash_host(locate(root, relative), algorithm))
}

///|
extern "js" fn set_exit(code : Int32) -> Unit =
  #| code => { process.exitCode = code; }
