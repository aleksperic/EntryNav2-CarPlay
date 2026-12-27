// SPDX-License-Identifier: GPL-3.0-or-later
// Ejects the Realtek driver-CD (0bda:1a2b only) so the adapter re-enumerates as Wi-Fi.
use std::{env, fs, fs::OpenOptions, os::fd::AsRawFd, process::exit};
extern "C" { fn ioctl(fd: i32, req: i32, ...) -> i32; }
#[repr(C)] struct Bulk { ep: u32, len: u32, timeout: u32, data: *mut u8 }
#[repr(C)] struct Ioc { ifno: i32, code: i32, data: *mut u8 }
const BULK: i32 = 0xC0105502u32 as i32;     // 32-bit ARM layout
const CLAIM: i32 = 0x8004550Fu32 as i32;
const RELEASE: i32 = 0x80045510u32 as i32;
const IOCTL: i32 = 0xC00C5512u32 as i32;
const DISCONNECT: i32 = 0x5516;
fn rd(p: String) -> String { fs::read_to_string(&p).unwrap_or_default().trim().to_string() }
fn err() -> std::io::Error { std::io::Error::last_os_error() }
fn main() {
    let port = env::args().nth(1).unwrap_or_else(|| { eprintln!("usage: usbswitch <port, e.g. 3-1>"); exit(2) });
    let s = format!("/sys/bus/usb/devices/{port}");
    let id = format!("{}:{}", rd(format!("{s}/idVendor")), rd(format!("{s}/idProduct")));
    if id != "0bda:1a2b" { eprintln!("refusing: {port} is '{id}', not 0bda:1a2b"); exit(3) }
    let (mut o, mut i) = (0u32, 0u32);
    for e in fs::read_dir(format!("{s}/{port}:1.0")).expect("interface") {
        let n = e.unwrap().file_name().into_string().unwrap();
        if let Some(h) = n.strip_prefix("ep_") {
            let a = u32::from_str_radix(h, 16).unwrap();
            if a & 0x80 != 0 { i = a } else { o = a }
        }
    }
    let b: u32 = rd(format!("{s}/busnum")).parse().unwrap(); let d: u32 = rd(format!("{s}/devnum")).parse().unwrap();
    let f = OpenOptions::new().read(true).write(true).open(format!("/dev/bus/usb/{b:03}/{d:03}")).expect("open usb device");
    let fd = f.as_raw_fd(); let mut ifn = 0u32;
    println!("device {b:03}/{d:03} out={o:#x} in={i:#x}");
    unsafe {
        let mut x = Ioc { ifno: 0, code: DISCONNECT, data: std::ptr::null_mut() };
        if ioctl(fd, IOCTL, &mut x) < 0 { println!("detach: {}", err()) }
        if ioctl(fd, CLAIM, &mut ifn) < 0 { eprintln!("claim: {}", err()); exit(4) }
        // allow medium removal, then START STOP UNIT with LoEj (eject)
        for (t, cdb) in [(1u8, [0x1eu8, 0, 0, 0, 0, 0]), (2, [0x1b, 0, 0, 0, 2, 0])] {
            let mut c = [0u8; 31]; c[..4].copy_from_slice(b"USBC"); c[4] = t; c[14] = 6; c[15..21].copy_from_slice(&cdb);
            let mut k = Bulk { ep: o, len: 31, timeout: 3000, data: c.as_mut_ptr() };
            let r = ioctl(fd, BULK, &mut k); println!("cmd {:#x}: {}", cdb[0], if r < 0 { err().to_string() } else { format!("sent {r}") });
            let mut a = [0u8; 13]; let mut k = Bulk { ep: i, len: 13, timeout: 3000, data: a.as_mut_ptr() };
            let r = ioctl(fd, BULK, &mut k); println!("  status: {}", if r < 0 { err().to_string() } else { format!("{r} bytes, code {}", a[12]) });
        }
        ioctl(fd, RELEASE, &mut ifn);
    }
}
