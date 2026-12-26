// Persistent zero-spawn Rust control daemon (`msl daemon` / `msl query`) over a local
// Unix domain socket (`~/.mac-sl/msl.sock`) for <0.1ms desktop UI queries.
use crate::{dir_size, fastpath, valid, CATALOG_OUTPUT};
use std::{
    fs,
    io::{BufRead, BufReader, Read, Write},
    os::unix::{
        fs::PermissionsExt,
        net::{UnixListener, UnixStream},
    },
    path::Path,
};

fn collect_list(root: &Path, home: &Path) -> String {
    let mut rows = Vec::new();
    if let Ok(entries) = fs::read_dir(root) {
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|s| s.to_str()) != Some("spec") || path.is_symlink() {
                continue;
            }
            let Some(stem) = path.file_stem().and_then(|s| s.to_str()) else {
                continue;
            };
            if !valid(stem) {
                continue;
            }
            let vm_dir = home.join(stem);
            if let Some(status) = fastpath::fast_vm_status(&vm_dir) {
                if let Ok(spec) = fs::read_to_string(&path) {
                    rows.push(format!("{stem}\t{status}\t{}", spec.trim()));
                }
            }
        }
    }
    rows.sort();
    if rows.is_empty() {
        String::new()
    } else {
        let mut out = rows.join("\n");
        out.push('\n');
        out
    }
}

fn collect_stats(root: &Path, home: &Path) -> String {
    let mut names = Vec::new();
    if let Ok(entries) = fs::read_dir(root) {
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|s| s.to_str()) != Some("spec") || path.is_symlink() {
                continue;
            }
            if let Some(stem) = path.file_stem().and_then(|s| s.to_str()) {
                if valid(stem) {
                    names.push(stem.to_string());
                }
            }
        }
    }
    names.sort();
    let mut out = String::new();
    for name in names {
        if let Some((pid, rss, cpu_ns, threads)) = fastpath::vm_stats(&home.join(&name)) {
            use std::fmt::Write;
            let _ = writeln!(out, "{name}\t{pid}\t{rss}\t{cpu_ns}\t{threads}");
        }
    }
    out
}

fn collect_info(root: &Path, home: &Path, cache_dir: &Path) -> String {
    let vm_bytes = dir_size(home);
    let cache_bytes = dir_size(cache_dir);
    let specs = fs::read_dir(root)
        .ok()
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| e.path().extension().and_then(|s| s.to_str()) == Some("spec"))
        .count();
    format!(
        "{}\t{}\t{}\t{}\n",
        env!("CARGO_PKG_VERSION"),
        specs,
        vm_bytes,
        cache_bytes
    )
}

pub fn serve(root: &Path, home: &Path, cache_dir: &Path) -> Result<(), String> {
    fs::create_dir_all(root).map_err(|e| e.to_string())?;
    let sock_path = root.join("msl.sock");
    let _ = fs::remove_file(&sock_path);
    let listener = UnixListener::bind(&sock_path)
        .map_err(|e| format!("Cannot bind msl daemon socket: {e}"))?;
    let _ = fs::set_permissions(&sock_path, fs::Permissions::from_mode(0o600));

    for stream in listener.incoming() {
        let Ok(mut stream) = stream else {
            continue;
        };
        let mut reader = BufReader::new(match stream.try_clone() {
            Ok(s) => s,
            Err(_) => continue,
        });
        let mut line = String::new();
        if reader.read_line(&mut line).is_err() {
            continue;
        }
        let cmd = line.trim();
        let should_exit = cmd == "shutdown";
        let response = match cmd {
            "ping" => b"PONG\n".to_vec(),
            "catalog" => CATALOG_OUTPUT.to_vec(),
            "list" => collect_list(root, home).into_bytes(),
            "stats" => collect_stats(root, home).into_bytes(),
            "info" => collect_info(root, home, cache_dir).into_bytes(),
            "shutdown" => b"BYE\n".to_vec(),
            _ => b"ERR\tUnknown daemon command\n".to_vec(),
        };
        let _ = stream.write_all(&response);
        let _ = stream.flush();
        if should_exit {
            break;
        }
    }
    let _ = fs::remove_file(&sock_path);
    Ok(())
}

pub fn query(root: &Path, command: &str) -> Result<String, String> {
    if !matches!(
        command,
        "ping" | "catalog" | "list" | "stats" | "info" | "shutdown"
    ) {
        return Err("Unsupported daemon query command.".into());
    }
    let sock_path = root.join("msl.sock");
    let mut stream =
        UnixStream::connect(&sock_path).map_err(|e| format!("msl daemon is not running: {e}"))?;
    stream
        .write_all(format!("{command}\n").as_bytes())
        .map_err(|e| e.to_string())?;
    let _ = stream.flush();
    let mut resp = String::new();
    stream
        .read_to_string(&mut resp)
        .map_err(|e| e.to_string())?;
    Ok(resp)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{thread, time::Duration};

    #[test]
    fn daemon_serves_ping_catalog_and_info_over_unix_socket() {
        let root = std::env::temp_dir().join(format!("macsl-daemon-{}", std::process::id()));
        let home = root.join("vms");
        let cache = root.join("cache");
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&home).unwrap();
        fs::create_dir_all(&cache).unwrap();

        let r = root.clone();
        let h = home.clone();
        let c = cache.clone();
        let handle = thread::spawn(move || serve(&r, &h, &c));

        // Wait briefly for socket bind
        for _ in 0..40 {
            if root.join("msl.sock").exists() {
                break;
            }
            thread::sleep(Duration::from_millis(10));
        }

        assert_eq!(query(&root, "ping").unwrap(), "PONG\n");
        let cat = query(&root, "catalog").unwrap();
        assert_eq!(cat.as_bytes(), CATALOG_OUTPUT);
        let info = query(&root, "info").unwrap();
        assert!(info.starts_with(env!("CARGO_PKG_VERSION")));
        assert_eq!(query(&root, "shutdown").unwrap(), "BYE\n");

        handle.join().unwrap().unwrap();
        assert!(!root.join("msl.sock").exists());
        let _ = fs::remove_dir_all(&root);
    }
}
