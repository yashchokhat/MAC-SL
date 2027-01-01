// MAC-SL Static ARM64 Linux Guest Agent (msl-guest)
// 100% pure std Rust — zero external crates — statically linked for aarch64-unknown-linux-musl.
// Listens on AF_VSOCK port 5000 and serves:
//   - OP_PING (1) -> OP_PONG (2): sub-ms health & CPU/RAM metrics
//   - OP_EXEC (3): exact-argv exec with separated stdout/stderr & exit code
//   - OP_PTY (8): concurrent Linux PTYs with SIGWINCH resize & Ctrl+C
//   - OP_PORTS_LIST (10) -> OP_PORTS_RESP (11): /proc/net/{tcp,tcp6,udp,udp6}
//   - OP_TCP_DIAL (12): dual-stack IPv4/IPv6 loopback TCP tunnel
//   - OP_UDP_RELAY (13): dual-stack loopback UDP datagram relay
use std::io::{self, Read, Write};

pub const VSOCK_PORT: u32 = 5000;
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
pub const OP_TCP_DIAL: u8 = 12;
pub const OP_UDP_RELAY: u8 = 13;
pub const OP_DIAL_OK: u8 = 14;
pub const OP_ERR: u8 = 15;
pub const OP_UDP_DGRAM: u8 = 16;
pub const OP_DESKTOP_DIAL: u8 = 17;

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

pub fn decode_argv(mut data: &[u8]) -> Option<Vec<String>> {
    if data.len() < 4 {
        return None;
    }
    let argc = u32::from_be_bytes([data[0], data[1], data[2], data[3]]) as usize;
    data = &data[4..];
    if argc > 4096 {
        return None;
    }
    let mut out = Vec::with_capacity(argc);
    for _ in 0..argc {
        if data.len() < 4 {
            return None;
        }
        let n = u32::from_be_bytes([data[0], data[1], data[2], data[3]]) as usize;
        data = &data[4..];
        if data.len() < n {
            return None;
        }
        let s = std::str::from_utf8(&data[..n]).ok()?.to_string();
        out.push(s);
        data = &data[n..];
    }
    Some(out)
}

pub fn decode_pty_request(data: &[u8]) -> Option<(u16, u16, Vec<String>)> {
    if data.len() < 8 {
        return None;
    }
    let cols = u16::from_be_bytes([data[0], data[1]]).max(1);
    let rows = u16::from_be_bytes([data[2], data[3]]).max(1);
    let argv = decode_argv(&data[4..])?;
    Some((cols, rows, argv))
}

pub fn parse_proc_net_ports(content: &str, proto: &str, is_tcp: bool) -> Vec<(String, u16)> {
    const RESERVED: &[u16] = &[22, 5901, 6080];
    let mut out = Vec::new();
    for line in content.lines().skip(1) {
        let fields: Vec<&str> = line.split_whitespace().collect();
        if fields.len() < 4 {
            continue;
        }
        if is_tcp && fields[3] != "0A" {
            continue;
        }
        if let Some((_, port_hex)) = fields[1].rsplit_once(':') {
            if let Ok(port) = u16::from_str_radix(port_hex, 16) {
                if port > 0 && !RESERVED.contains(&port) {
                    let entry = (proto.to_string(), port);
                    if !out.contains(&entry) {
                        out.push(entry);
                    }
                }
            }
        }
    }
    out
}

#[cfg(target_os = "linux")]
mod linux {
    use super::*;
    use std::{
        ffi::{CStr, CString},
        fs,
        net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr, TcpStream, UdpSocket},
        os::{
            raw::{c_char, c_int, c_uint, c_ulong, c_void},
            unix::{io::RawFd, process::CommandExt},
        },
        process::{Command, Stdio},
        sync::{Arc, Mutex},
        thread,
        time::Duration,
    };

    const AF_VSOCK: c_int = 40;
    const SOCK_STREAM: c_int = 1;
    const VMADDR_CID_ANY: c_uint = 0xFFFF_FFFF;
    const SOL_SOCKET: c_int = 1;
    const SO_REUSEADDR: c_int = 2;
    const O_RDWR: c_int = 2;
    const O_NOCTTY: c_int = 0x100;
    const TIOCSWINSZ: c_ulong = 0x5414;
    const TIOCSCTTY: c_ulong = 0x540E;
    const WNOHANG: c_int = 1;
    const SIGKILL: c_int = 9;
    const SIGHUP: c_int = 1;
    const SIGPIPE: c_int = 13;
    const SHUT_WR: c_int = 1;
    const SIG_IGN: usize = 1;

    #[repr(C)]
    struct SockAddrVm {
        svm_family: u16,
        svm_reserved1: u16,
        svm_port: u32,
        svm_cid: u32,
        svm_flags: u8,
        svm_zero: [u8; 3],
    }

    #[repr(C)]
    struct WinSize {
        ws_row: u16,
        ws_col: u16,
        ws_xpixel: u16,
        ws_ypixel: u16,
    }

    #[repr(C)]
    struct Passwd {
        pw_name: *mut c_char,
        pw_passwd: *mut c_char,
        pw_uid: u32,
        pw_gid: u32,
        pw_gecos: *mut c_char,
        pw_dir: *mut c_char,
        pw_shell: *mut c_char,
    }

    extern "C" {
        fn socket(domain: c_int, ty: c_int, protocol: c_int) -> c_int;
        fn setsockopt(
            fd: c_int,
            level: c_int,
            optname: c_int,
            optval: *const c_void,
            optlen: u32,
        ) -> c_int;
        fn bind(fd: c_int, addr: *const c_void, addrlen: u32) -> c_int;
        fn listen(fd: c_int, backlog: c_int) -> c_int;
        fn accept(fd: c_int, addr: *mut c_void, addrlen: *mut u32) -> c_int;
        fn close(fd: c_int) -> c_int;
        fn read(fd: c_int, buf: *mut c_void, count: usize) -> isize;
        fn write(fd: c_int, buf: *const c_void, count: usize) -> isize;
        fn posix_openpt(flags: c_int) -> c_int;
        fn grantpt(fd: c_int) -> c_int;
        fn unlockpt(fd: c_int) -> c_int;
        fn ptsname_r(fd: c_int, buf: *mut c_char, buflen: usize) -> c_int;
        fn open(path: *const c_char, flags: c_int) -> c_int;
        fn ioctl(fd: c_int, request: c_ulong, ...) -> c_int;
        fn fork() -> c_int;
        fn setsid() -> c_int;
        fn dup2(oldfd: c_int, newfd: c_int) -> c_int;
        fn execvp(file: *const c_char, argv: *const *const c_char) -> c_int;
        fn _exit(status: c_int) -> !;
        fn waitpid(pid: c_int, status: *mut c_int, options: c_int) -> c_int;
        fn kill(pid: c_int, sig: c_int) -> c_int;
        fn signal(signum: c_int, handler: usize) -> usize;
        fn shutdown(fd: c_int, how: c_int) -> c_int;
        fn getpwnam(name: *const c_char) -> *mut Passwd;
        fn getuid() -> u32;
        fn setgid(gid: u32) -> c_int;
        fn setuid(uid: u32) -> c_int;
        fn chdir(path: *const c_char) -> c_int;
        fn setenv(name: *const c_char, value: *const c_char, overwrite: c_int) -> c_int;
        fn dup(fd: c_int) -> c_int;
    }

    struct FdStream(RawFd);

    impl FdStream {
        fn try_clone_fd(&self) -> io::Result<Self> {
            let nfd = unsafe { dup(self.0) };
            if nfd < 0 {
                return Err(io::Error::last_os_error());
            }
            Ok(Self(nfd))
        }
    }

    impl Read for FdStream {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            loop {
                let n = unsafe { read(self.0, buf.as_mut_ptr().cast(), buf.len()) };
                if n < 0 {
                    let e = io::Error::last_os_error();
                    if e.kind() == io::ErrorKind::Interrupted {
                        continue;
                    }
                    return Err(e);
                }
                return Ok(n as usize);
            }
        }
    }

    impl Write for FdStream {
        fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
            loop {
                let n = unsafe { write(self.0, buf.as_ptr().cast(), buf.len()) };
                if n < 0 {
                    let e = io::Error::last_os_error();
                    if e.kind() == io::ErrorKind::Interrupted {
                        continue;
                    }
                    return Err(e);
                }
                return Ok(n as usize);
            }
        }
        fn flush(&mut self) -> io::Result<()> {
            Ok(())
        }
    }

    impl Drop for FdStream {
        fn drop(&mut self) {
            if self.0 >= 0 {
                unsafe { close(self.0) };
            }
        }
    }

    fn lookup_macsl_user() -> Option<(u32, u32, String, String)> {
        let cname = CString::new("macsl").ok()?;
        let pw = unsafe { getpwnam(cname.as_ptr()) };
        if pw.is_null() {
            return None;
        }
        unsafe {
            let dir = if (*pw).pw_dir.is_null() {
                "/home/macsl".into()
            } else {
                CStr::from_ptr((*pw).pw_dir).to_string_lossy().into_owned()
            };
            let shell = if (*pw).pw_shell.is_null() {
                "/bin/sh".into()
            } else {
                CStr::from_ptr((*pw).pw_shell)
                    .to_string_lossy()
                    .into_owned()
            };
            Some(((*pw).pw_uid, (*pw).pw_gid, dir, shell))
        }
    }

    fn build_ping_payload() -> String {
        let uptime_ms = fs::read_to_string("/proc/uptime")
            .ok()
            .and_then(|s| s.split_whitespace().next()?.parse::<f64>().ok())
            .map(|s| (s * 1000.0) as u64)
            .unwrap_or(0);
        let mut mem_total = 0u64;
        let mut mem_avail = 0u64;
        if let Ok(mem) = fs::read_to_string("/proc/meminfo") {
            for line in mem.lines() {
                if let Some(rest) = line.strip_prefix("MemTotal:") {
                    mem_total = rest
                        .split_whitespace()
                        .next()
                        .and_then(|v| v.parse().ok())
                        .unwrap_or(0);
                } else if let Some(rest) = line.strip_prefix("MemAvailable:") {
                    mem_avail = rest
                        .split_whitespace()
                        .next()
                        .and_then(|v| v.parse().ok())
                        .unwrap_or(0);
                }
            }
        }
        let load1 = fs::read_to_string("/proc/loadavg")
            .ok()
            .and_then(|s| s.split_whitespace().next().map(String::from))
            .unwrap_or_else(|| "0.00".into());
        let cpus = thread::available_parallelism()
            .map(|n| n.get())
            .unwrap_or(1);
        format!("ok\t{uptime_ms}\t{mem_total}\t{mem_avail}\t{load1}\t{cpus}")
    }

    fn collect_ports() -> String {
        let mut all = Vec::new();
        for (path, proto, is_tcp) in [
            ("/proc/net/tcp", "tcp", true),
            ("/proc/net/tcp6", "tcp6", true),
            ("/proc/net/udp", "udp", false),
            ("/proc/net/udp6", "udp6", false),
        ] {
            if let Ok(txt) = fs::read_to_string(path) {
                for item in parse_proc_net_ports(&txt, proto, is_tcp) {
                    if !all.contains(&item) {
                        all.push(item);
                    }
                }
            }
        }
        let mut out = String::new();
        for (proto, port) in all {
            out.push_str(&format!("{proto}\t{port}\n"));
        }
        out
    }

    fn send_frame(writer: &Arc<Mutex<FdStream>>, op: u8, payload: &[u8]) -> io::Result<()> {
        let mut w = writer
            .lock()
            .map_err(|_| io::Error::other("writer poisoned"))?;
        write_frame(&mut *w, op, payload)
    }

    fn handle_exec(reader: &mut FdStream, writer: Arc<Mutex<FdStream>>, argv: Vec<String>) {
        if argv.is_empty() {
            let _ = send_frame(&writer, OP_ERR, b"Empty exec argv");
            return;
        }
        let mut cmd = Command::new(&argv[0]);
        cmd.args(&argv[1..])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .env(
                "PATH",
                "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
            );
        if unsafe { getuid() } == 0 {
            if let Some((uid, gid, home, _)) = lookup_macsl_user() {
                cmd.uid(uid)
                    .gid(gid)
                    .env("HOME", &home)
                    .env("USER", "macsl")
                    .current_dir(&home);
            }
        }
        let mut child = match cmd.spawn() {
            Ok(c) => c,
            Err(e) => {
                let _ = send_frame(&writer, OP_ERR, e.to_string().as_bytes());
                let _ = send_frame(&writer, OP_EXIT, &127i32.to_be_bytes());
                return;
            }
        };

        let mut c_stdin = child.stdin.take();
        let mut c_stdout = child.stdout.take().unwrap();
        let mut c_stderr = child.stderr.take().unwrap();

        let w_out = writer.clone();
        let t_out = thread::spawn(move || {
            let mut buf = [0u8; 32768];
            while let Ok(n) = c_stdout.read(&mut buf) {
                if n == 0 {
                    break;
                }
                if send_frame(&w_out, OP_STDOUT, &buf[..n]).is_err() {
                    break;
                }
            }
        });

        let w_err = writer.clone();
        let t_err = thread::spawn(move || {
            let mut buf = [0u8; 32768];
            while let Ok(n) = c_stderr.read(&mut buf) {
                if n == 0 {
                    break;
                }
                if send_frame(&w_err, OP_STDERR, &buf[..n]).is_err() {
                    break;
                }
            }
        });

        // Read stdin frames on a helper or inline until EOF/exit
        let mut in_reader = match reader.try_clone_fd() {
            Ok(r) => Some(r),
            Err(_) => None,
        };
        let t_in = thread::spawn(move || {
            if let (Some(mut r), Some(mut stdin)) = (in_reader.take(), c_stdin.take()) {
                while let Ok((op, payload)) = read_frame(&mut r) {
                    if op != OP_STDIN {
                        break;
                    }
                    if payload.is_empty() {
                        break;
                    }
                    if stdin.write_all(&payload).is_err() {
                        break;
                    }
                    let _ = stdin.flush();
                }
            }
        });

        let code = child.wait().ok().and_then(|s| s.code()).unwrap_or(1);
        let _ = t_out.join();
        let _ = t_err.join();
        let _ = send_frame(&writer, OP_EXIT, &code.to_be_bytes());
        drop(t_in);
    }

    fn default_shell() -> String {
        if let Some((_, _, _, sh)) = lookup_macsl_user() {
            if fs::metadata(&sh).is_ok() {
                return sh;
            }
        }
        if fs::metadata("/bin/bash").is_ok() {
            "/bin/bash".into()
        } else {
            "/bin/sh".into()
        }
    }

    fn set_pty_size(fd: RawFd, cols: u16, rows: u16) {
        let ws = WinSize {
            ws_row: rows.max(1),
            ws_col: cols.max(1),
            ws_xpixel: 0,
            ws_ypixel: 0,
        };
        unsafe {
            ioctl(fd, TIOCSWINSZ, &ws);
        }
    }

    fn handle_pty(
        mut reader: FdStream,
        writer: Arc<Mutex<FdStream>>,
        cols: u16,
        rows: u16,
        argv: Vec<String>,
    ) {
        let master = unsafe { posix_openpt(O_RDWR | O_NOCTTY) };
        if master < 0 || unsafe { grantpt(master) } != 0 || unsafe { unlockpt(master) } != 0 {
            if master >= 0 {
                unsafe { close(master) };
            }
            let _ = send_frame(&writer, OP_ERR, b"Cannot allocate PTY");
            let _ = send_frame(&writer, OP_EXIT, &1i32.to_be_bytes());
            return;
        }
        let mut name_buf = [0 as c_char; 128];
        if unsafe { ptsname_r(master, name_buf.as_mut_ptr(), name_buf.len()) } != 0 {
            unsafe { close(master) };
            let _ = send_frame(&writer, OP_ERR, b"ptsname_r failed");
            let _ = send_frame(&writer, OP_EXIT, &1i32.to_be_bytes());
            return;
        }
        set_pty_size(master, cols, rows);

        let pid = unsafe { fork() };
        if pid < 0 {
            unsafe { close(master) };
            let _ = send_frame(&writer, OP_ERR, b"fork failed");
            let _ = send_frame(&writer, OP_EXIT, &1i32.to_be_bytes());
            return;
        }
        if pid == 0 {
            unsafe {
                close(master);
                setsid();
                let slave = open(name_buf.as_ptr(), O_RDWR);
                if slave < 0 {
                    _exit(126);
                }
                ioctl(slave, TIOCSCTTY, 0 as c_int);
                dup2(slave, 0);
                dup2(slave, 1);
                dup2(slave, 2);
                if slave > 2 {
                    close(slave);
                }
                let set_env = |k: &str, v: &str| {
                    if let (Ok(ck), Ok(cv)) = (CString::new(k), CString::new(v)) {
                        setenv(ck.as_ptr(), cv.as_ptr(), 1);
                    }
                };
                set_env("TERM", "xterm-256color");
                set_env(
                    "PATH",
                    "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
                );
                if getuid() == 0 {
                    if let Some((uid, gid, home, _)) = lookup_macsl_user() {
                        set_env("HOME", &home);
                        set_env("USER", "macsl");
                        if let Ok(ch) = CString::new(home.as_str()) {
                            let _ = chdir(ch.as_ptr());
                        }
                        let _ = setgid(gid);
                        let _ = setuid(uid);
                    }
                }
                let cmd_vec = if argv.is_empty() {
                    let sh = default_shell();
                    vec![sh, "-l".into()]
                } else {
                    argv
                };
                let c_args: Vec<CString> = cmd_vec
                    .iter()
                    .filter_map(|s| CString::new(s.as_str()).ok())
                    .collect();
                if c_args.is_empty() {
                    _exit(127);
                }
                let mut ptrs: Vec<*const c_char> = c_args.iter().map(|s| s.as_ptr()).collect();
                ptrs.push(std::ptr::null());
                execvp(ptrs[0], ptrs.as_ptr());
                _exit(127);
            }
        }

        // Parent: pump master <-> client frames
        let master_dup = unsafe { dup(master) };
        let w_out = writer.clone();
        let t_out = thread::spawn(move || {
            let mut buf = [0u8; 16384];
            loop {
                let n = unsafe { read(master, buf.as_mut_ptr().cast(), buf.len()) };
                if n <= 0 {
                    break;
                }
                if send_frame(&w_out, OP_STDOUT, &buf[..n as usize]).is_err() {
                    break;
                }
            }
            unsafe { close(master) };
        });

        let t_in = thread::spawn(move || {
            while let Ok((op, payload)) = read_frame(&mut reader) {
                match op {
                    OP_STDIN => {
                        if payload.is_empty() {
                            break;
                        }
                        let mut off = 0;
                        while off < payload.len() {
                            let n = unsafe {
                                write(
                                    master_dup,
                                    payload[off..].as_ptr().cast(),
                                    payload.len() - off,
                                )
                            };
                            if n <= 0 {
                                break;
                            }
                            off += n as usize;
                        }
                    }
                    OP_RESIZE if payload.len() == 4 => {
                        let c = u16::from_be_bytes([payload[0], payload[1]]);
                        let r = u16::from_be_bytes([payload[2], payload[3]]);
                        set_pty_size(master_dup, c, r);
                    }
                    _ => break,
                }
            }
            unsafe {
                kill(pid, SIGHUP);
                close(master_dup);
            }
        });

        let mut status: c_int = 0;
        let code = loop {
            let res = unsafe { waitpid(pid, &mut status, WNOHANG) };
            if res == pid {
                break if (status & 0x7f) == 0 {
                    (status >> 8) & 0xff
                } else {
                    128 + (status & 0x7f)
                };
            }
            if res < 0 {
                break 1;
            }
            thread::sleep(Duration::from_millis(15));
        };
        let _ = t_out.join();
        let _ = send_frame(&writer, OP_EXIT, &code.to_be_bytes());
        unsafe { kill(pid, SIGKILL) };
        drop(t_in);
    }

    fn dial_tcp(is_ipv6: bool, port: u16) -> io::Result<TcpStream> {
        let primary = if is_ipv6 {
            SocketAddr::new(IpAddr::V6(Ipv6Addr::LOCALHOST), port)
        } else {
            SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port)
        };
        let fallback = if is_ipv6 {
            SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port)
        } else {
            SocketAddr::new(IpAddr::V6(Ipv6Addr::LOCALHOST), port)
        };
        TcpStream::connect_timeout(&primary, Duration::from_secs(3))
            .or_else(|_| TcpStream::connect_timeout(&fallback, Duration::from_secs(2)))
    }

    fn handle_tcp_dial(
        mut reader: FdStream,
        writer: Arc<Mutex<FdStream>>,
        is_ipv6: bool,
        port: u16,
    ) {
        if matches!(port, 0 | 22 | 5901 | 6080) {
            let _ = send_frame(&writer, OP_ERR, b"Reserved port");
            return;
        }
        let mut upstream = match dial_tcp(is_ipv6, port) {
            Ok(s) => s,
            Err(e) => {
                let _ = send_frame(&writer, OP_ERR, e.to_string().as_bytes());
                return;
            }
        };
        if send_frame(&writer, OP_DIAL_OK, &[]).is_err() {
            return;
        }
        let mut up_write = match upstream.try_clone() {
            Ok(s) => s,
            Err(_) => return,
        };
        let w_out = writer.clone();
        let t_out = thread::spawn(move || {
            let mut buf = [0u8; 32768];
            while let Ok(n) = upstream.read(&mut buf) {
                if n == 0 {
                    break;
                }
                let mut w = match w_out.lock() {
                    Ok(g) => g,
                    Err(_) => break,
                };
                if w.write_all(&buf[..n]).is_err() {
                    break;
                }
            }
            if let Ok(w) = w_out.lock() {
                unsafe { shutdown(w.0, SHUT_WR) };
            }
        });
        let mut buf = [0u8; 32768];
        while let Ok(n) = reader.read(&mut buf) {
            if n == 0 {
                break;
            }
            if up_write.write_all(&buf[..n]).is_err() {
                break;
            }
        }
        let _ = up_write.shutdown(std::net::Shutdown::Both);
        let _ = t_out.join();
    }

    fn handle_udp_relay(
        mut reader: FdStream,
        writer: Arc<Mutex<FdStream>>,
        is_ipv6: bool,
        port: u16,
    ) {
        if matches!(port, 0 | 22 | 5901 | 6080) {
            let _ = send_frame(&writer, OP_ERR, b"Reserved port");
            return;
        }
        let bind_addr = if is_ipv6 { "[::1]:0" } else { "127.0.0.1:0" };
        let target = if is_ipv6 {
            SocketAddr::new(IpAddr::V6(Ipv6Addr::LOCALHOST), port)
        } else {
            SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port)
        };
        let sock = match UdpSocket::bind(bind_addr) {
            Ok(s) => s,
            Err(e) => {
                let _ = send_frame(&writer, OP_ERR, e.to_string().as_bytes());
                return;
            }
        };
        let _ = sock.set_read_timeout(Some(Duration::from_secs(30)));
        if send_frame(&writer, OP_DIAL_OK, &[]).is_err() {
            return;
        }
        let sock_read = match sock.try_clone() {
            Ok(s) => s,
            Err(_) => return,
        };
        let w_out = writer.clone();
        let t_out = thread::spawn(move || {
            let mut buf = [0u8; 65507];
            loop {
                match sock_read.recv(&mut buf) {
                    Ok(n) => {
                        if send_frame(&w_out, OP_UDP_DGRAM, &buf[..n]).is_err() {
                            break;
                        }
                    }
                    Err(e)
                        if e.kind() == io::ErrorKind::WouldBlock
                            || e.kind() == io::ErrorKind::TimedOut =>
                    {
                        break;
                    }
                    Err(_) => break,
                }
            }
        });
        while let Ok((op, payload)) = read_frame(&mut reader) {
            if op != OP_UDP_DGRAM {
                break;
            }
            if sock.send_to(&payload, target).is_err() {
                break;
            }
        }
        let _ = t_out.join();
    }

    fn handle_desktop_dial(mut reader: FdStream, writer: Arc<Mutex<FdStream>>) {
        // Dedicated private GUI desktop tunnel: allows loopback-only port 6080 while general
        // OP_TCP_DIAL / OP_UDP_RELAY keep reserved ports (22, 5901, 6080) blocked.
        let mut upstream = match dial_tcp(false, 6080) {
            Ok(s) => s,
            Err(e) => {
                let _ = send_frame(&writer, OP_ERR, e.to_string().as_bytes());
                return;
            }
        };
        if send_frame(&writer, OP_DIAL_OK, &[]).is_err() {
            return;
        }
        let mut up_write = match upstream.try_clone() {
            Ok(s) => s,
            Err(_) => return,
        };
        let w_out = writer.clone();
        let t_out = thread::spawn(move || {
            let mut buf = [0u8; 32768];
            while let Ok(n) = upstream.read(&mut buf) {
                if n == 0 {
                    break;
                }
                let mut w = match w_out.lock() {
                    Ok(g) => g,
                    Err(_) => break,
                };
                if w.write_all(&buf[..n]).is_err() {
                    break;
                }
            }
            if let Ok(w) = w_out.lock() {
                unsafe { shutdown(w.0, SHUT_WR) };
            }
        });
        let mut buf = [0u8; 32768];
        while let Ok(n) = reader.read(&mut buf) {
            if n == 0 {
                break;
            }
            if up_write.write_all(&buf[..n]).is_err() {
                break;
            }
        }
        let _ = up_write.shutdown(std::net::Shutdown::Both);
        let _ = t_out.join();
    }

    fn handle_conn(fd: RawFd) {
        let mut reader = FdStream(fd);
        let writer = match reader.try_clone_fd() {
            Ok(w) => Arc::new(Mutex::new(w)),
            Err(_) => return,
        };
        loop {
            let (op, payload) = match read_frame(&mut reader) {
                Ok(f) => f,
                Err(_) => break,
            };
            match op {
                OP_PING => {
                    let info = build_ping_payload();
                    if send_frame(&writer, OP_PONG, info.as_bytes()).is_err() {
                        break;
                    }
                }
                OP_PORTS_LIST => {
                    let list = collect_ports();
                    if send_frame(&writer, OP_PORTS_RESP, list.as_bytes()).is_err() {
                        break;
                    }
                }
                OP_EXEC => match decode_argv(&payload) {
                    Some(argv) => {
                        handle_exec(&mut reader, writer, argv);
                        break;
                    }
                    None => {
                        let _ = send_frame(&writer, OP_ERR, b"Malformed OP_EXEC");
                        break;
                    }
                },
                OP_PTY => match decode_pty_request(&payload) {
                    Some((cols, rows, argv)) => {
                        handle_pty(reader, writer, cols, rows, argv);
                        break;
                    }
                    None => {
                        let _ = send_frame(&writer, OP_ERR, b"Malformed OP_PTY");
                        break;
                    }
                },
                OP_TCP_DIAL if payload.len() == 3 => {
                    let is_ipv6 = payload[0] == 1;
                    let port = u16::from_be_bytes([payload[1], payload[2]]);
                    handle_tcp_dial(reader, writer, is_ipv6, port);
                    break;
                }
                OP_UDP_RELAY if payload.len() == 3 => {
                    let is_ipv6 = payload[0] == 1;
                    let port = u16::from_be_bytes([payload[1], payload[2]]);
                    handle_udp_relay(reader, writer, is_ipv6, port);
                    break;
                }
                OP_DESKTOP_DIAL => {
                    handle_desktop_dial(reader, writer);
                    break;
                }
                _ => {
                    let _ = send_frame(&writer, OP_ERR, b"Unsupported opcode");
                    break;
                }
            }
        }
    }

    pub fn serve() -> Result<(), String> {
        unsafe {
            signal(SIGPIPE, SIG_IGN);
        }
        let fd = unsafe { socket(AF_VSOCK, SOCK_STREAM, 0) };
        if fd < 0 {
            return Err(format!(
                "socket(AF_VSOCK) failed: {}",
                io::Error::last_os_error()
            ));
        }
        let one: c_int = 1;
        unsafe {
            setsockopt(
                fd,
                SOL_SOCKET,
                SO_REUSEADDR,
                (&one as *const c_int).cast(),
                std::mem::size_of::<c_int>() as u32,
            );
        }
        let addr = SockAddrVm {
            svm_family: AF_VSOCK as u16,
            svm_reserved1: 0,
            svm_port: VSOCK_PORT,
            svm_cid: VMADDR_CID_ANY,
            svm_flags: 0,
            svm_zero: [0; 3],
        };
        if unsafe {
            bind(
                fd,
                (&addr as *const SockAddrVm).cast(),
                std::mem::size_of::<SockAddrVm>() as u32,
            )
        } != 0
        {
            let err = io::Error::last_os_error();
            unsafe { close(fd) };
            return Err(format!("bind(AF_VSOCK:{VSOCK_PORT}) failed: {err}"));
        }
        if unsafe { listen(fd, 64) } != 0 {
            let err = io::Error::last_os_error();
            unsafe { close(fd) };
            return Err(format!("listen(AF_VSOCK) failed: {err}"));
        }
        // Keep accepting connections forever; each runs in its own thread.
        loop {
            let cfd = unsafe { accept(fd, std::ptr::null_mut(), std::ptr::null_mut()) };
            if cfd < 0 {
                let err = io::Error::last_os_error();
                if err.kind() == io::ErrorKind::Interrupted {
                    continue;
                }
                thread::sleep(Duration::from_millis(50));
                continue;
            }
            thread::spawn(move || handle_conn(cfd));
        }
    }
}

fn main() {
    #[cfg(target_os = "linux")]
    {
        if let Err(e) = linux::serve() {
            eprintln!("msl-guest error: {e}");
            std::process::exit(1);
        }
    }
    #[cfg(not(target_os = "linux"))]
    {
        eprintln!("msl-guest is built for Linux ARM64 guests (aarch64-unknown-linux-musl).");
        std::process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frame_roundtrip() {
        let mut buf = Vec::new();
        write_frame(&mut buf, OP_PING, b"hello").unwrap();
        let mut cursor = io::Cursor::new(buf);
        let (op, payload) = read_frame(&mut cursor).unwrap();
        assert_eq!(op, OP_PING);
        assert_eq!(payload, b"hello");
    }

    #[test]
    fn decodes_argv_and_pty_with_spaces() {
        let mut p = Vec::new();
        p.extend_from_slice(&120u16.to_be_bytes());
        p.extend_from_slice(&40u16.to_be_bytes());
        p.extend_from_slice(&2u32.to_be_bytes());
        for s in ["ls", "/tmp/my dir"] {
            p.extend_from_slice(&(s.len() as u32).to_be_bytes());
            p.extend_from_slice(s.as_bytes());
        }
        let (cols, rows, argv) = decode_pty_request(&p).unwrap();
        assert_eq!((cols, rows), (120, 40));
        assert_eq!(argv, vec!["ls", "/tmp/my dir"]);
    }

    #[test]
    fn parses_proc_net_ports_and_filters_reserved() {
        let sample = "\
  sl  local_address rem_address   st
   0: 00000000:0016 00000000:0000 0A
   1: 0100007F:0BB8 00000000:0000 0A
   2: 00000000:170D 00000000:0000 0A
   3: 0100007F:1F40 0100007F:C001 01
";
        let ports = parse_proc_net_ports(sample, "tcp", true);
        assert_eq!(ports, vec![("tcp".to_string(), 3000)]);
    }
}
