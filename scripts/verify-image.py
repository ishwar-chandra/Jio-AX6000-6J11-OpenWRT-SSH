#!/usr/bin/env python3
"""Validate built images against the boot layout the device is known to accept.

Checks, for each artifact:
  * factory .ubi  - UBI geometry, volume name ``kernel``, FIT kernel load/entry
                    at 0x41000000, and a real initramfs cpio inside the kernel.
                    A kernel-only UBI boots to a panic: flash.sh points bootcmd
                    at that slot, so this is a soft brick.
  * sysupgrade     - tar layout (CONTROL/kernel/root), CONTROL board, FIT
                    load/entry, squashfs rootfs magic.
  * .itb           - FIT load/entry and initramfs presence.

Usage: scripts/verify-image.py dist/*.ubi dist/*.bin [more artifacts]
Exit status: 0 all checks pass, 1 any check failed, 2 usage/unknown format.
"""

import gzip
import lzma
import os
import struct
import sys
import tarfile

UBI_MAGIC = b"UBI#"
FDT_MAGIC = b"\xd0\x0d\xfe\xed"
KERNEL_LOAD = 0x41000000
KNOWN_BOARDS = {"jiorouter,ax6000-jidu6j11", "jiorouter_ax6000-jidu6j11"}


class CheckError(Exception):
    pass


def fdt_nodes(data):
    if data[:4] != FDT_MAGIC:
        raise CheckError("not an FDT/FIT image")
    (magic, totalsize, off_struct, off_strings, off_rsv) = struct.unpack(">5I", data[:20])
    (ver, last_comp, boot_cpuid, size_strings, size_struct) = struct.unpack(">5I", data[20:40])
    pos, end = off_struct, off_struct + size_struct
    stack, root = [], []
    while pos < end:
        tok = struct.unpack(">I", data[pos:pos + 4])[0]
        pos += 4
        if tok == 1:  # BEGIN_NODE
            z = data.index(b"\0", pos)
            name = data[pos:z].decode("latin1")
            pos += (len(name) + 1 + 3) & ~3
            node = {"name": name, "props": {}, "children": []}
            (stack[-1]["children"] if stack else root).append(node)
            stack.append(node)
        elif tok == 2:  # END_NODE
            if stack:
                stack.pop()
        elif tok == 3:  # PROP
            plen, nameoff = struct.unpack(">2I", data[pos:pos + 8])
            pos += 8
            z = data.index(b"\0", off_strings + nameoff)
            pname = data[off_strings + nameoff:z].decode("latin1")
            stack[-1]["props"][pname] = data[pos:pos + plen]
            pos += (plen + 3) & ~3
        elif tok == 4:  # NOP
            pass
        elif tok == 9:  # END
            break
        else:
            raise CheckError("bad FDT token %d" % tok)
    return root[0], totalsize


def child(node, name):
    for c in node["children"]:
        if c["name"] == name:
            return c
    return None


def props_str(node, key):
    v = node["props"].get(key)
    return None if v is None else v.rstrip(b"\0").decode("latin1")


def prop_u32(node, key):
    v = node["props"].get(key)
    if v is None or len(v) < 4:
        return None
    return struct.unpack(">I", v[:4])[0]


def fit_kernel(data):
    root, totalsize = fdt_nodes(data)
    images = child(root, "images")
    if images is None:
        raise CheckError("FIT has no /images")
    kernel = None
    for c in images["children"]:
        if c["name"].startswith("kernel"):
            kernel = c
            break
    if kernel is None:
        raise CheckError("FIT has no kernel image node")
    return {
        "description": props_str(kernel, "description"),
        "compression": props_str(kernel, "compression"),
        "load": prop_u32(kernel, "load"),
        "entry": prop_u32(kernel, "entry"),
        "data": kernel["props"].get("data", b""),
    }


def cpio_entries(data, off, limit=200000):
    """Count entries of a newc cpio archive starting at off; 0 if not one."""
    count = 0
    while count < limit:
        hdr = data[off:off + 110]
        if len(hdr) < 110 or hdr[:6] not in (b"070701", b"070702"):
            return 0
        try:
            fields = [int(hdr[6 + i * 8:14 + i * 8], 16) for i in range(13)]
        except ValueError:
            return 0
        namesize, filesize = fields[11], fields[6]
        if namesize < 1 or namesize > 4096 or filesize > 200 * 1024 * 1024:
            return 0
        name = data[off + 110:off + 110 + namesize - 1]
        if name == b"TRAILER!!!":
            return count
        off = ((off + 110 + namesize + 3) & ~3) + ((filesize + 3) & ~3)
        count += 1
    return 0


def has_cpio(data):
    i = 0
    while True:
        j = data.find(b"070701", i)
        if j < 0:
            return False
        if cpio_entries(data, j) >= 20:
            return True
        i = j + 1

def xz_streams(data):
    """Yield each raw xz stream found in data, decompressed."""
    magic = b"\xfd7zXZ\x00"
    i = data.find(magic)
    while i >= 0:
        try:
            out = lzma.LZMADecompressor().decompress(data[i:])
        except Exception:
            out = b""
        if out:
            yield out
        i = data.find(magic, i + 1)

def has_initramfs(image):
    """True only if the kernel Image embeds a validated cpio initramfs.

    OpenWrt may compress the embedded initramfs (the kit config selects XZ),
    so the raw cpio magic is not always visible in the Image.
    """
    if has_cpio(image):
        return True
    for blob in xz_streams(image):
        if has_cpio(blob):
            return True
    return False


def kernel_image(kernel):
    data = kernel["data"]
    if not data:
        raise CheckError("kernel node has no inline data")
    if kernel["compression"] == "gzip":
        try:
            return gzip.decompress(data)
        except Exception as exc:
            raise CheckError("kernel gzip does not decompress: %s" % exc)
    if kernel["compression"] in (None, "none"):
        return data
    raise CheckError("unsupported kernel compression %r" % kernel["compression"])


def check_fit(kernel_raw, need_initramfs):
    k = fit_kernel(kernel_raw)
    if k["load"] != KERNEL_LOAD or k["entry"] != KERNEL_LOAD:
        raise CheckError("FIT load/entry is %s/%s, expected 0x%08x (bootm relies on it)"
                         % (hex(k["load"] or 0), hex(k["entry"] or 0), KERNEL_LOAD))
    if need_initramfs:
        image = kernel_image(k)
        if not has_initramfs(image):
            raise CheckError("kernel Image has no initramfs cpio: booting it panics, "
                             "and bootcmd would point at that slot (soft brick)")
    return k


def ubi_volume(path):
    with open(path, "rb") as f:
        blob = f.read()
    if blob[:4] != UBI_MAGIC:
        raise CheckError("not a UBI image")
    vid_off, data_off = struct.unpack(">II", blob[16:24])
    second = blob.find(UBI_MAGIC, 4)
    if second < 0:
        raise CheckError("cannot determine PEB size")
    peb = second
    if peb <= data_off:
        raise CheckError("invalid UBI geometry (peb %d, data offset %d)" % (peb, data_off))
    leb = peb - data_off
    # Volume table lives in the data area of the first layout PEB.
    # Each record is 168 bytes; find the one bootcmd reads by name.
    rec_size = 168
    name = None
    for rec in range(128):
        r = blob[data_off + rec * rec_size:data_off + (rec + 1) * rec_size]
        if len(r) < rec_size:
            break
        name_len = struct.unpack(">H", r[14:16])[0]
        if name_len == 0 or name_len > 127:
            continue
        candidate = r[16:16 + name_len].decode("latin1", "replace")
        if candidate == "kernel":
            name = candidate
            if r[144] & 0x01:
                raise CheckError("volume 'kernel' has autoresize set; "
                                 "U-Boot would read past the FIT")
            break
    if name is None:
        raise CheckError("volume table has no 'kernel' volume; bootcmd reads it by name")
    start = None
    for i in range(2, len(blob) // peb):
        off = i * peb
        if blob[off:off + 4] != UBI_MAGIC:
            raise CheckError("PEB %d has no UBI header" % i)
        vid = off + vid_off
        if blob[vid:vid + 4] != b"UBI!":
            raise CheckError("PEB %d has no UBI VID header" % i)
        if blob[off + data_off:off + data_off + 4] == FDT_MAGIC:
            start = i
            break
    if start is None:
        raise CheckError("no FIT found at the start of any UBI volume")
    if name != "kernel":
        raise CheckError("boot volume is named %r, bootcmd reads 'kernel'" % name)
    out = bytearray()
    for i in range(start, len(blob) // peb):
        out += blob[i * peb + data_off:i * peb + peb]
    if len(out) < 8:
        raise CheckError("empty kernel volume")
    totalsize = struct.unpack(">I", out[4:8])[0]
    check_fit(bytes(out[:totalsize]), need_initramfs=True)
    return peb, data_off, leb, name, totalsize


def check_ubi(path):
    peb, data_off, leb, name, totalsize = ubi_volume(path)
    return ("UBI peb=%d data=%d leb=%d volume=%s fit=%d, initramfs present"
            % (peb, data_off, leb, name, totalsize))


def tar_members(path):
    with tarfile.open(path, "r:") as t:
        out = {}
        for m in t.getmembers():
            out[os.path.basename(m.name)] = m
        return t, out


def check_sysupgrade(path):
    with tarfile.open(path, "r:") as t:
        members = {os.path.basename(m.name): m for m in t.getmembers()}
        for need in ("CONTROL", "kernel", "root"):
            if need not in members:
                raise CheckError("sysupgrade tar is missing %r" % need)
        control = t.extractfile(members["CONTROL"]).read().decode("latin1", "replace").strip()
        board = ""
        for line in control.splitlines():
            if line.startswith("BOARD="):
                board = line.split("=", 1)[1].strip()
        if not board:
            raise CheckError("CONTROL has no BOARD= line")
        if board not in KNOWN_BOARDS:
            raise CheckError("CONTROL BOARD=%r does not match the device (%s)"
                             % (board, " / ".join(sorted(KNOWN_BOARDS))))
        kernel = t.extractfile(members["kernel"]).read()
        check_fit(kernel, need_initramfs=False)
        root = t.extractfile(members["root"]).read(4)
    if root != b"hsqs":
        raise CheckError("root member is not a squashfs image")
    return "tar CONTROL board=%s, FIT ok, squashfs root ok" % board


def detect_and_check(path):
    with open(path, "rb") as f:
        head = f.read(512)
    if head[:4] == UBI_MAGIC:
        return check_ubi(path)
    if head[:4] == FDT_MAGIC:
        with open(path, "rb") as f:
            check_fit(f.read(), need_initramfs=True)
        return "FIT load/entry ok, initramfs present"
    if len(head) >= 300 and head[257:262] == b"ustar":
        return check_sysupgrade(path)
    raise CheckError("unrecognized artifact format")


def main(argv):
    if len(argv) < 2:
        print(__doc__.strip().splitlines()[0], file=sys.stderr)
        print("usage: %s FILE..." % argv[0], file=sys.stderr)
        return 2
    failed = 0
    for path in argv[1:]:
        try:
            detail = detect_and_check(path)
            print("OK   %s: %s" % (path, detail))
        except CheckError as exc:
            print("FAIL %s: %s" % (path, exc), file=sys.stderr)
            failed = 1
        except (OSError, tarfile.TarError) as exc:
            print("FAIL %s: %s" % (path, exc), file=sys.stderr)
            failed = 1
    return failed


if __name__ == "__main__":
    sys.exit(main(sys.argv))
