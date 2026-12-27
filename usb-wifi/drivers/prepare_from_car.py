#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Makes the two files the driver build needs from files copied off YOUR OWN head unit.

usage: prepare_from_car.py DIR
DIR holds:  zImage     /boot/zImage-3.12.25-FR21.0
            kallsyms   /proc/kallsyms (read as root)
            modules/   /lib/modules/3.12.25-FR21.0
Writes DIR/config and DIR/Module.symvers. They come from BMW's software: do not publish them.
"""
import glob, os, struct, sys, zlib

KVER = "3.12.25-FR21.0"
BASE = 0x80008000


def unlz4(d):
    """The kernel inside a zImage is a legacy LZ4 stream: magic, then [size][block]..."""
    p = d.find(b"\x02\x21\x4c\x18")
    if p < 0:
        sys.exit("no LZ4 kernel found in zImage: this is not the expected head unit version")
    p += 4
    out = bytearray()
    while p + 4 <= len(d):
        n = struct.unpack_from("<I", d, p)[0]
        p += 4
        if n == 0 or n > 9000000 or p + n > len(d):
            break
        e = p + n
        while p < e:
            t = d[p]; p += 1
            l = t >> 4
            if l == 15:
                while True:
                    b = d[p]; p += 1; l += b
                    if b != 255: break
            out += d[p:p + l]; p += l
            if p >= e:
                break
            o = d[p] | d[p + 1] << 8; p += 2
            m = t & 15
            if m == 15:
                while True:
                    b = d[p]; p += 1; m += b
                    if b != 255: break
            m += 4
            s = len(out) - o
            if o >= m:
                out += out[s:s + m]
            else:
                c = bytes(out[s:]); out += (c * (m // o + 1))[:m]
        p = e
    return bytes(out)


def sections(b):
    so, = struct.unpack_from("<I", b, 32)
    n, si = struct.unpack_from("<HH", b, 48)
    S = [struct.unpack_from("<10I", b, so + 40 * i) for i in range(n)]
    st = S[si]
    name = lambda o: b[st[4] + o:b.index(b"\0", st[4] + o)].decode()
    return {name(s[0]): b[s[4]:s[4] + s[5]] for s in S if s[1] != 8}


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    d = sys.argv[1]
    v = unlz4(open(os.path.join(d, "zImage"), "rb").read())
    i = v.find(b"Linux version ")
    print(v[i:i + 60].decode("latin1"))
    if ("Linux version " + KVER).encode() not in v:
        sys.exit("wrong kernel: these drivers are only for " + KVER)

    mods = [f for f in glob.glob(os.path.join(d, "modules", "**", "*.ko"), recursive=True) if os.path.isfile(f)]
    cfg = [f for f in mods if os.path.basename(f) == "configs.ko"]
    if not cfg:
        sys.exit("configs.ko not found below modules/")
    b = open(cfg[0], "rb").read()
    with open(os.path.join(d, "config"), "wb") as o:
        o.write(zlib.decompressobj(31).decompress(b[b.find(b"IKCFG_ST") + 8:]))

    ks = {}
    for l in open(os.path.join(d, "kallsyms")):
        f = l.split()
        if len(f) == 3:
            ks.setdefault(f[2], int(f[0], 16))
    if not ks.get("__start___ksymtab"):
        sys.exit("kallsyms has no addresses: copy it as root")
    string = lambda a: v[a - BASE:v.index(b"\0", a - BASE)].decode("latin1")
    crc = {}
    for kind in ("", "_gpl"):
        a, e, c = (ks[x + kind] for x in ("__start___ksymtab", "__stop___ksymtab", "__start___kcrctab"))
        for i in range((e - a) // 8):
            crc[string(struct.unpack_from("<I", v, a - BASE + 8 * i + 4)[0])] = \
                struct.unpack_from("<I", v, c - BASE + 4 * i)[0]

    used, own = {}, {}
    for f in mods:
        s = sections(open(f, "rb").read())
        x = s.get("__versions", b"")
        for i in range(0, len(x), 64):
            used[x[i + 4:i + 64].split(b"\0")[0].decode()] = struct.unpack_from("<I", x, i)[0]
        sy, st = s.get(".symtab", b""), s.get(".strtab", b"")
        for i in range(0, len(sy), 16):
            a, val = struct.unpack_from("<II", sy, i)
            n = st[a:st.index(b"\0", a)].decode("latin1") if a < len(st) else ""
            if n.startswith("__crc_"):
                own[n[6:]] = (val, os.path.relpath(f, os.path.join(d, "modules"))[:-3])
    both = [n for n in used if n in crc]
    good = sum(used[n] == crc[n] for n in both)
    print("kernel symbols %d, agree with the car's own modules: %d of %d" % (len(crc), good, len(both)))
    if not both or good != len(both):
        sys.exit("the symbol list does not match the modules: do not build with it")
    with open(os.path.join(d, "Module.symvers"), "w") as o:
        for n, c in sorted(crc.items()):
            o.write("%#010x\t%s\tvmlinux\tEXPORT_SYMBOL\n" % (c, n))
        for n, (c, m) in sorted(own.items()):
            if n not in crc:
                o.write("%#010x\t%s\t%s\tEXPORT_SYMBOL\n" % (c, n, m))
    print("wrote config and Module.symvers")


main()
