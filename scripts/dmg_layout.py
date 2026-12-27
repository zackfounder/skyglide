#!/usr/bin/env python3
"""Writes the .DS_Store of a mounted disk image, so that the Finder shows the background and puts the icons in place.
The usual way is to script the Finder, which opens windows on the screen of whoever builds. This writes the file itself, with nothing but Python and macOS.
Usage: dmg_layout.py /Volumes/NAME background.tiff NAME=x,y ..."""
import ctypes, os, plistlib, struct, sys

PAGE = 4096

def utf(name): b = name.encode("utf-16-be"); return struct.pack(">I", len(b) // 2) + b
def record(name, code, kind, data):
    if kind == b"blob": data = struct.pack(">I", len(data)) + data
    return (name.lower(), code), utf(name) + code + kind + data

def store(records):
    """One B-tree leaf inside Apple's buddy allocated file. Enough for a disk image, which has a handful of entries."""
    rows = [r for _, r in sorted(records, key=lambda r: r[0])]
    leaf = struct.pack(">II", 0, len(rows)) + b"".join(rows)
    if len(leaf) > PAGE: raise ValueError(f"too much for one page: {len(leaf)}")
    tree = struct.pack(">5I", 2, 0, len(rows), 1, PAGE)
    # Block 0 is the book of blocks, at 2048. Block 1 describes the tree, at 32. Block 2 is the leaf, at 4096.
    blocks = [2048 | 11, 32 | 5, 4096 | 12]
    book = struct.pack(">II", len(blocks), 0) + struct.pack(">256I", *(blocks + [0] * (256 - len(blocks)))) + struct.pack(">I", 1) + b"\x04DSDB" + struct.pack(">I", 1)
    for n in range(32): book += struct.pack(">II", 1, 1 << n) if n in (6, 7, 8, 9, 10) or 13 <= n <= 30 else struct.pack(">I", 0)
    out = bytearray(4 + 8192)
    def put(at, b): out[4 + at:4 + at + len(b)] = b
    out[0:4] = struct.pack(">I", 1)
    put(0, b"Bud1" + struct.pack(">III", 2048, 2048, 2048) + bytes.fromhex("0000100c00000087000020 0b00000000".replace(" ", "")))
    put(32, tree); put(2048, book); put(4096, leaf)
    return bytes(out)

def read(data):
    """Reads any .DS_Store back, as (name, code, value). For the tests."""
    def at(off, n): return data[4 + off:4 + off + n]
    if data[:8] != b"\0\0\0\1Bud1": raise ValueError("not a .DS_Store")
    off, size, again = struct.unpack(">III", at(4, 12)); assert off == again
    book = at(off, size); count = struct.unpack(">I", book[:4])[0]; blocks = struct.unpack(f">{count}I", book[8:8 + 4 * count])
    p = 8 + 4 * ((count + 255) // 256 * 256); names = {}; n = struct.unpack(">I", book[p:p + 4])[0]; p += 4
    for _ in range(n): k = book[p]; names[book[p + 1:p + 1 + k]] = struct.unpack(">I", book[p + 1 + k:p + 5 + k])[0]; p += 5 + k
    def block(i): a = blocks[i]; return at(a & ~31, 1 << (a & 31))
    root, _, total, _, _ = struct.unpack(">5I", block(names[b"DSDB"])[:20]); out = []
    def node(i):
        b = block(i); nxt, c = struct.unpack(">II", b[:8]); p = 8
        for _ in range(c):
            if nxt: node(struct.unpack(">I", b[p:p + 4])[0]); p += 4
            k = struct.unpack(">I", b[p:p + 4])[0]; name = b[p + 4:p + 4 + 2 * k].decode("utf-16-be"); p += 4 + 2 * k
            code, kind = b[p:p + 4], b[p + 4:p + 8]; p += 8
            if kind in (b"blob", b"ustr"): k = struct.unpack(">I", b[p:p + 4])[0] * (2 if kind == b"ustr" else 1); v = b[p + 4:p + 4 + k]; p += 4 + k
            else: k = {b"bool": 1, b"long": 4, b"shor": 4, b"type": 4, b"comp": 8, b"dutc": 8}[kind]; v = b[p:p + k]; p += k
            out.append((name, code, v))
        if nxt: node(nxt)
    node(root); assert len(out) == total; return out

def alias(path):
    """The kind of file reference which the icon view keeps for its background."""
    cs = ctypes.CDLL("/System/Library/Frameworks/CoreServices.framework/CoreServices"); ref = (ctypes.c_ubyte * 80)(); h = ctypes.c_void_p()
    if cs.FSPathMakeRef(path.encode(), ref, None) or cs.FSNewAlias(None, ref, ctypes.byref(h)): raise OSError("no alias for " + path)
    cs.GetHandleSize.restype = ctypes.c_long; cs.GetHandleSize.argtypes = [ctypes.c_void_p]
    return ctypes.string_at(ctypes.cast(h, ctypes.POINTER(ctypes.c_void_p))[0], cs.GetHandleSize(h))
def tidy(a):
    """Takes out where the disk image itself lay on the Mac that built it. Nobody needs that, and it names the builder's folders."""
    out, i = bytearray(a[:150]), 150
    while i + 4 <= len(a):
        tag, n = struct.unpack(">hH", a[i:i + 4]); end = i + 4 + n + (n & 1)
        if tag == -1: out += a[i:i + 4]; break
        if tag != 20: out += a[i:end]
        i = end
    out[4:6] = struct.pack(">H", len(out)); return bytes(out)

def layout(picture, places, width=600, height=400):
    a = tidy(alias(picture)); pl = lambda d: plistlib.dumps(d, fmt=plistlib.FMT_BINARY)
    icons = {"viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": a, "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0, "arrangeBy": "none", "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0,
             "iconSize": 96.0, "textSize": 13.0, "labelOnBottom": True, "showIconPreview": True, "showItemInfo": False, "scrollPositionX": 0.0, "scrollPositionY": 0.0}
    window = {"ShowStatusBar": False, "ShowSidebar": False, "ShowToolbar": False, "ShowTabView": False, "ShowPathbar": False, "ContainerShowSidebar": False, "WindowBounds": f"{{{{240, 240}}, {{{width}, {height + 28}}}}}"}
    r = [record(".", b"bwsp", b"blob", pl(window)), record(".", b"icvp", b"blob", pl(icons)), record(".", b"icvl", b"type", b"icnv"), record(".", b"vSrn", b"long", struct.pack(">I", 1))]
    return store(r + [record(n, b"Iloc", b"blob", struct.pack(">II", x, y) + b"\xff" * 6 + b"\0\0") for n, (x, y) in places.items()])

if __name__ == "__main__":
    vol, picture, *rest = sys.argv[1:]
    places = {n: tuple(int(v) for v in p.split(",")) for n, p in (r.rsplit("=", 1) for r in rest)}
    with open(os.path.join(vol, ".DS_Store"), "wb") as f: f.write(layout(os.path.join(vol, picture), places))
