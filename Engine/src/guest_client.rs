// Host-side client for MAC-SL's static ARM64 Linux guest agent (`msl-guest`) over `agent.sock`
// (bridged by `msl-vz` to AF_VSOCK port 5000), plus SSH-over-NAT/vsock fallback builder.
use std::{
    fs,
    io::{self, Read, Write},
    os::unix::net::UnixStream,
    path::Path,
    process::Command,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex,
    },
    thread,
    time::Duration,
};

pub const MAX_FRAME: usize = 1024 * 1024;

pub const OP_PING: u8 = 1;
pub const OP_PONG: u8 = 2;
pub const OP_EXEC: u8 = 3;
pub const OP_STDIN: u8 = 4;
pub const OP_STDOUT: u8 = 5;
pub const OP_STDERR: u8 = 6;
pub const OP_EXIT: u8 = 7;
pub const OP_PTY: u8 = 8;
pub const OP_RESIZE: u8 = 9;
pub const OP_PORTS_LIST: u8 = 10;
pub const OP_PORTS_RESP: u8 = 11;
pub const OP_DIAL_OK: u8 = 14;
pub const OP_ERR: u8 = 15;
pub const OP_DESKTOP_DIAL: u8 = 17;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentHealth {
    pub uptime_ms: u64,
    pub mem_total_kb: u64,
    pub mem_avail_kb: u64,
    pub load1: String,
    pub cpus: u32,
}

pub fn is_disabled() -> bool {
    std::env::var("MACSL_DISABLE_GUEST_AGENT").ok().as_deref() == Some("1")
}

pub fn write_frame<W: Write>(w: &mut W, op: u8, payload: &[u8]) -> io::Result<()> {
    if payload.len() > MAX_FRAME {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "frame payload exceeds limit",
        ));
    }
    let mut hdr = [0u8; 5];
    hdr[0] = op;
    hdr[1..5].copy_from_slice(&(payload.len() as u32).to_be_bytes());
    w.write_all(&hdr)?;
    if !payload.is_empty() {
        w.write_all(payload)?;
    }
    w.flush()
}

pub fn read_frame<R: Read>(r: &mut R) -> io::Result<(u8, Vec<u8>)> {
    let mut hdr = [0u8; 5];
    r.read_exact(&mut hdr)?;
    let op = hdr[0];
    let len = u32::from_be_bytes([hdr[1], hdr[2], hdr[3], hdr[4]]) as usize;
    if len > MAX_FRAME {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "frame too large",
        ));
    }
    let mut buf = vec![0u8; len];
    if len > 0 {
        r.read_exact(&mut buf)?;
    }
    Ok((op, buf))
}

pub fn encode_argv(args: &[String]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&(args.len() as u32).to_be_bytes());
    for arg in args {
        let bytes = arg.as_bytes();
        out.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
        out.extend_from_slice(bytes);
    }
    out
}

pub fn encode_pty_request(cols: u16, rows: u16, args: &[String]) -> Vec<u8> {
    let mut out = Vec::with_capacity(8);
    out.extend_from_slice(&cols.max(1).to_be_bytes());
    out.extend_from_slice(&rows.max(1).to_be_bytes());
    out.extend_from_slice(&encode_argv(args));
    out
}

pub fn encode_resize(cols: u16, rows: u16) -> [u8; 4] {
    let c = cols.max(1).to_be_bytes();
    let r = rows.max(1).to_be_bytes();
    [c[0], c[1], r[0], r[1]]
}

fn connect(agent_sock: &Path, timeout: Option<Duration>) -> Result<UnixStream, String> {
    if is_disabled() {
        return Err("Guest agent disabled by MACSL_DISABLE_GUEST_AGENT=1.".into());
    }
    if !agent_sock.exists() {
        return Err("Guest agent socket not available.".into());
    }
    let stream = UnixStream::connect(agent_sock)
        .map_err(|e| format!("Cannot connect to guest agent socket: {e}"))?;
    let _ = stream.set_read_timeout(timeout);
    let _ = stream.set_write_timeout(Some(Duration::from_secs(5)));
    Ok(stream)
}

pub fn ping(agent_sock: &Path, timeout: Duration) -> Result<AgentHealth, String> {
    let mut stream = connect(agent_sock, Some(timeout))?;
    write_frame(&mut stream, OP_PING, &[]).map_err(|e| e.to_string())?;
    let (op, payload) = read_frame(&mut stream).map_err(|e| e.to_string())?;
    if op != OP_PONG {
        return Err("Unexpected response from guest agent.".into());
    }
    let text = String::from_utf8_lossy(&payload);
    let parts: Vec<&str> = text.trim().split('\t').collect();
    if parts.len() < 6 || parts[0] != "ok" {
        return Err("Malformed guest agent health response.".into());
    }
    Ok(AgentHealth {
        uptime_ms: parts[1].parse().unwrap_or(0),
        mem_total_kb: parts[2].parse().unwrap_or(0),
        mem_avail_kb: parts[3].parse().unwrap_or(0),
        load1: parts[4].to_string(),
        cpus: parts[5].parse().unwrap_or(1),
    })
}

pub fn list_ports(agent_sock: &Path) -> Result<Vec<(String, u16)>, String> {
    let mut stream = connect(agent_sock, Some(Duration::from_secs(3)))?;
    write_frame(&mut stream, OP_PORTS_LIST, &[]).map_err(|e| e.to_string())?;
    let (op, payload) = read_frame(&mut stream).map_err(|e| e.to_string())?;
    if op != OP_PORTS_RESP {
        return Err("Unexpected port list response from guest agent.".into());
    }
    let text = String::from_utf8_lossy(&payload);
    let mut out = Vec::new();
    for line in text.lines() {
        if let Some((proto, p)) = line.split_once('\t') {
            if let Ok(port) = p.parse::<u16>() {
                out.push((proto.to_string(), port));
            }
        }
    }
    Ok(out)
}

pub fn exec(agent_sock: &Path, args: &[String]) -> Result<i32, String> {
    if args.is_empty() {
        return Err("Empty command.".into());
    }
    let mut stream = connect(agent_sock, None)?;
    let req = encode_argv(args);
    write_frame(&mut stream, OP_EXEC, &req).map_err(|e| e.to_string())?;
    let mut writer = stream.try_clone().map_err(|e| e.to_string())?;
    let done = Arc::new(AtomicBool::new(false));
    let done_in = done.clone();
    let _stdin_thread = thread::spawn(move || {
        let mut stdin = io::stdin();
        let mut buf = [0u8; 16384];
        while !done_in.load(Ordering::Relaxed) {
            match stdin.read(&mut buf) {
                Ok(0) => {
                    let _ = write_frame(&mut writer, OP_STDIN, &[]);
                    break;
                }
                Ok(n) => {
                    if write_frame(&mut writer, OP_STDIN, &buf[..n]).is_err() {
                        break;
                    }
                }
                Err(_) => break,
            }
        }
    });

    let mut exit_code = 1;
    let mut got_exit = false;
    while let Ok((op, payload)) = read_frame(&mut stream) {
        match op {
            OP_STDOUT => {
                let mut out = io::stdout().lock();
                let _ = out.write_all(&payload);
                let _ = out.flush();
            }
            OP_STDERR => {
                let mut err = io::stderr().lock();
                let _ = err.write_all(&payload);
                let _ = err.flush();
            }
            OP_ERR => {
                let mut err = io::stderr().lock();
                let _ = err.write_all(&payload);
                let _ = writeln!(err);
            }
            OP_EXIT if payload.len() == 4 => {
                exit_code = i32::from_be_bytes([payload[0], payload[1], payload[2], payload[3]]);
                got_exit = true;
                break;
            }
            _ => break,
        }
    }
    done.store(true, Ordering::Relaxed);
    if !got_exit {
        return Err("Guest agent disconnected before command completed.".into());
    }
    Ok(exit_code)
}

#[cfg(target_os = "macos")]
mod term {
    use std::os::raw::{c_int, c_ulong, c_void};

    const TIOCGWINSZ: c_ulong = 0x4008_7468;
    const TCSANOW: c_int = 0;

    #[repr(C)]
    #[derive(Clone, Copy)]
    struct WinSize {
        ws_row: u16,
        ws_col: u16,
        ws_xpixel: u16,
        ws_ypixel: u16,
    }

    #[repr(C)]
    #[derive(Clone, Copy)]
    pub struct Termios {
        c_iflag: u64,
        c_oflag: u64,
        c_cflag: u64,
        c_lflag: u64,
        c_cc: [u8; 20],
        c_ispeed: u64,
        c_ospeed: u64,
    }

    extern "C" {
        fn isatty(fd: c_int) -> c_int;
        fn ioctl(fd: c_int, request: c_ulong, ...) -> c_int;
        fn tcgetattr(fd: c_int, termios_p: *mut Termios) -> c_int;
        fn tcsetattr(fd: c_int, actions: c_int, termios_p: *const Termios) -> c_int;
        fn cfmakeraw(termios_p: *mut Termios);
    }

    pub fn window_size() -> (u16, u16) {
        let mut ws = WinSize {
            ws_row: 24,
            ws_col: 80,
            ws_xpixel: 0,
            ws_ypixel: 0,
        };
        if unsafe { ioctl(0, TIOCGWINSZ, &mut ws as *mut WinSize as *mut c_void) } == 0
            && ws.ws_col > 0
            && ws.ws_row > 0
        {
            (ws.ws_col, ws.ws_row)
        } else {
            (80, 24)
        }
    }

    pub struct RawGuard(Option<Termios>);

    impl RawGuard {
        pub fn enter() -> Self {
            if unsafe { isatty(0) } != 1 {
                return Self(None);
            }
            let mut orig = std::mem::MaybeUninit::<Termios>::uninit();
            if unsafe { tcgetattr(0, orig.as_mut_ptr()) } != 0 {
                return Self(None);
            }
            let saved = unsafe { orig.assume_init() };
            let mut raw = saved;
            unsafe {
                cfmakeraw(&mut raw);
                tcsetattr(0, TCSANOW, &raw);
            }
            Self(Some(saved))
        }
    }

    impl Drop for RawGuard {
        fn drop(&mut self) {
            if let Some(orig) = self.0.take() {
                unsafe {
                    tcsetattr(0, TCSANOW, &orig);
                }
            }
        }
    }
}

#[cfg(not(target_os = "macos"))]
mod term {
    pub fn window_size() -> (u16, u16) {
        (80, 24)
    }
    pub struct RawGuard;
    impl RawGuard {
        pub fn enter() -> Self {
            Self
        }
    }
}

pub fn pty_shell(agent_sock: &Path, args: &[String]) -> Result<i32, String> {
    let mut stream = connect(agent_sock, None)?;
    let (init_cols, init_rows) = term::window_size();
    let req = encode_pty_request(init_cols, init_rows, args);
    write_frame(&mut stream, OP_PTY, &req).map_err(|e| e.to_string())?;

    let _raw_guard = term::RawGuard::enter();
    let writer = Arc::new(Mutex::new(stream.try_clone().map_err(|e| e.to_string())?));
    let done = Arc::new(AtomicBool::new(false));

    // Poll window size so resizing terminal tabs sends OP_RESIZE -> SIGWINCH cleanly
    let w_resize = writer.clone();
    let done_resize = done.clone();
    let resize_thread = thread::spawn(move || {
        let mut last = (init_cols, init_rows);
        while !done_resize.load(Ordering::Relaxed) {
            thread::sleep(Duration::from_millis(120));
            let cur = term::window_size();
            if cur != last {
                last = cur;
                let payload = encode_resize(cur.0, cur.1);
                if let Ok(mut w) = w_resize.lock() {
                    if write_frame(&mut *w, OP_RESIZE, &payload).is_err() {
                        break;
                    }
                }
            }
        }
    });

    let w_in = writer.clone();
    let done_in = done.clone();
    let _stdin_thread = thread::spawn(move || {
        let mut stdin = io::stdin();
        let mut buf = [0u8; 4096];
        while !done_in.load(Ordering::Relaxed) {
            match stdin.read(&mut buf) {
                Ok(0) => {
                    if let Ok(mut w) = w_in.lock() {
                        let _ = write_frame(&mut *w, OP_STDIN, &[]);
                    }
                    break;
                }
                Ok(n) => {
                    if let Ok(mut w) = w_in.lock() {
                        if write_frame(&mut *w, OP_STDIN, &buf[..n]).is_err() {
                            break;
                        }
                    }
                }
                Err(_) => break,
            }
        }
    });

    let mut exit_code = 0;
    while let Ok((op, payload)) = read_frame(&mut stream) {
        match op {
            OP_STDOUT => {
                let mut out = io::stdout().lock();
                let _ = out.write_all(&payload);
                let _ = out.flush();
            }
            OP_ERR => {
                let mut err = io::stderr().lock();
                let _ = err.write_all(&payload);
                let _ = writeln!(err);
            }
            OP_EXIT if payload.len() == 4 => {
                exit_code = i32::from_be_bytes([payload[0], payload[1], payload[2], payload[3]]);
                break;
            }
            _ => break,
        }
    }
    done.store(true, Ordering::Relaxed);
    let _ = resize_thread.join();
    Ok(exit_code)
}

fn shell_quote(arg: &str) -> String {
    format!("'{}'", arg.replace('\'', "'\\''"))
}

/// Accepts loopback-only connections on `listener` and relays each to guest `127.0.0.1:6080`
/// over the dedicated `OP_DESKTOP_DIAL` vsock channel until `stop` becomes true.
pub fn run_vsock_desktop_tunnel(
    agent_sock: &Path,
    listener: std::net::TcpListener,
    stop: Arc<AtomicBool>,
) {
    let _ = listener.set_nonblocking(true);
    while !stop.load(Ordering::Relaxed) {
        match listener.accept() {
            Ok((mut client, _)) => {
                let sock_path = agent_sock.to_path_buf();
                thread::spawn(move || {
                    let Ok(mut agent) = connect(&sock_path, Some(Duration::from_secs(5))) else {
                        return;
                    };
                    if write_frame(&mut agent, OP_DESKTOP_DIAL, &[]).is_err() {
                        return;
                    }
                    let Ok((op, _)) = read_frame(&mut agent) else {
                        return;
                    };
                    if op != OP_DIAL_OK {
                        return;
                    }
                    let _ = agent.set_read_timeout(None);
                    let _ = agent.set_write_timeout(None);
                    let Ok(mut client_w) = client.try_clone() else {
                        return;
                    };
                    let Ok(mut agent_w) = agent.try_clone() else {
                        return;
                    };
                    let t = thread::spawn(move || {
                        let mut buf = [0u8; 32768];
                        while let Ok(n) = agent.read(&mut buf) {
                            if n == 0 || client_w.write_all(&buf[..n]).is_err() {
                                break;
                            }
                        }
                        let _ = client_w.shutdown(std::net::Shutdown::Both);
                    });
                    let mut buf = [0u8; 32768];
                    while let Ok(n) = client.read(&mut buf) {
                        if n == 0 || agent_w.write_all(&buf[..n]).is_err() {
                            break;
                        }
                    }
                    let _ = agent_w.shutdown(std::net::Shutdown::Both);
                    let _ = t.join();
                });
            }
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                thread::sleep(Duration::from_millis(50));
            }
            Err(_) => break,
        }
    }
}

/// Checks whether the guest agent is reachable and accepts the dedicated desktop dial opcode.
#[cfg(test)]
pub fn probe_desktop_vsock(agent_sock: &Path) -> bool {
    let Ok(mut stream) = connect(agent_sock, Some(Duration::from_secs(2))) else {
        return false;
    };
    if write_frame(&mut stream, OP_DESKTOP_DIAL, &[]).is_err() {
        return false;
    }
    matches!(read_frame(&mut stream), Ok((OP_DIAL_OK, _)))
}

/// Direct OpenSSH fallback command for native VZ VMs (used when `msl-guest` is unavailable or disabled).
pub fn direct_vz_ssh_command(
    vm_dir: &Path,
    name: &str,
    extra_args: &[String],
    force_tty: bool,
) -> Option<Command> {
    let ssh_cfg = vm_dir.join("ssh.config");
    if !ssh_cfg.is_file() || ssh_cfg.is_symlink() {
        return None;
    }
    let pid_file = vm_dir.join("vz.pid");
    let pid = fs::read_to_string(pid_file)
        .ok()?
        .trim()
        .parse::<i32>()
        .ok()?;
    if !crate::fastpath::pid_alive(pid) {
        return None;
    }
    let mut ssh = Command::new("/usr/bin/ssh");
    if force_tty {
        ssh.arg("-t");
    }
    ssh.args(["-F"])
        .arg(&ssh_cfg)
        .args(["-o", "LogLevel=ERROR", "--", &format!("macsl-{name}")])
        .args(extra_args.iter().map(|s| shell_quote(s)));
    Some(ssh)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wire_frame_and_argv_roundtrip() {
        let args = vec!["touch".to_string(), "/tmp/my test file.txt".to_string()];
        let encoded = encode_argv(&args);
        let mut wire = Vec::new();
        write_frame(&mut wire, OP_EXEC, &encoded).unwrap();
        let mut cursor = io::Cursor::new(wire);
        let (op, payload) = read_frame(&mut cursor).unwrap();
        assert_eq!(op, OP_EXEC);
        assert_eq!(payload, encoded);

        let pty = encode_pty_request(132, 43, &args);
        assert_eq!(&pty[0..2], &132u16.to_be_bytes());
        assert_eq!(&pty[2..4], &43u16.to_be_bytes());
        assert_eq!(encode_resize(100, 30), [0, 100, 0, 30]);
        let mut desktop_wire = Vec::new();
        write_frame(&mut desktop_wire, OP_DESKTOP_DIAL, &[]).unwrap();
        let (dop, dpayload) = read_frame(&mut io::Cursor::new(desktop_wire)).unwrap();
        assert_eq!(dop, OP_DESKTOP_DIAL);
        assert!(dpayload.is_empty());
        assert!(!probe_desktop_vsock(Path::new("/nonexistent/agent.sock")));
    }

    #[test]
    fn direct_vz_ssh_fallback_requires_pid_and_config() {
        let tmp = std::env::temp_dir().join(format!("macsl-vz-ssh-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();
        assert!(direct_vz_ssh_command(&tmp, "dev", &[], false).is_none());
        fs::write(tmp.join("ssh.config"), "Host macsl-dev\n").unwrap();
        fs::write(tmp.join("vz.pid"), format!("{}\n", std::process::id())).unwrap();
        let cmd =
            direct_vz_ssh_command(&tmp, "dev", &["ls".into(), "/tmp/a b".into()], true).unwrap();
        let args: Vec<String> = cmd
            .get_args()
            .map(|a| a.to_string_lossy().into_owned())
            .collect();
        assert!(args.contains(&"-t".to_string()));
        assert!(args.contains(&"macsl-dev".to_string()));
        assert!(args.contains(&"'/tmp/a b'".to_string()));
        let _ = fs::remove_dir_all(&tmp);
    }
}
