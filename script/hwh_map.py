#!/usr/bin/env python3
"""hwh_map.py -- register-segment addresses of the linked design as ONE master sees them.

    from hwh_map import register_segments
    segs = register_segments("build_dir_x/kernel.xsa", "M_AXI_FPD")   # {instance: (base, high)}

Reads the top-level hardware hand-off (inside the v++ kernel.xsa, or a bare .hwh) and
returns every REGISTER slave segment reachable from `master`, keyed by cell instance.

Why: ip_layout.json's m_base_address is whatever view v++ put into the xclbin's IP_LAYOUT.
Since the shell lets the PCIe host reach the kernel control interconnect as well
(doc/secure-shell.md section 6), that is the HOST view (0x202_000x_xxxx), and the ARM must
not use it: the ARM (CIPS M_AXI_FPD) sees the same registers at 0xA4xx_xxxx. 2026-10-26 the
ARM version service took the host-view address from the device tree and died with an
SError. The ARM-side generators (kernel_table.py, base_address.py) therefore take the
address from the hand-off with master M_AXI_FPD (master_view: only when the design HAS that
master -- on a platform without an ARM, e.g. an Alveo card, ip_layout.json's address is the
only view and is kept); host_map.py does the same for the host with CPM_PCIE_NOC_0.
"""
import re, sys, zipfile


class NoHandoff(Exception):
    """the file is not a hardware hand-off and holds none (e.g. an Alveo platform's hw.xsa)"""


def read_hwh(path):
    if path.endswith('.hwh'):
        return open(path, 'r', errors='replace').read()
    with zipfile.ZipFile(path) as z:
        names = [n for n in z.namelist() if n.endswith('.hwh') and '/' not in n.strip('/')]
        if not names:
            names = [n for n in z.namelist() if n.endswith('.hwh')]
        if not names:
            raise NoHandoff(f"{path}: no .hwh inside")
        names.sort(key=lambda n: z.getinfo(n).file_size, reverse=True)   # top level = largest
        return z.read(names[0]).decode('utf-8', errors='replace')


def register_segments(path, master):
    """{instance: (base, high)} of the REGISTER segments `master` can reach (lowest base per cell)."""
    hwh = read_hwh(path)
    rx = re.compile(r'<MEMRANGE\s+([^>]*)/>')
    attr = re.compile(r'(\w+)="([^"]*)"')
    segs = {}
    for m in rx.finditer(hwh):
        a = dict(attr.findall(m.group(1)))
        if a.get('MASTERBUSINTERFACE') != master or a.get('MEMTYPE') != 'REGISTER':
            continue
        inst = a.get('INSTANCE', '')
        base, high = int(a['BASEVALUE'], 16), int(a['HIGHVALUE'], 16)
        if inst not in segs or base < segs[inst][0]:
            segs[inst] = (base, high)
    return segs


def master_view(path, master):
    """register_segments(path, master), or None when the design has no such master.

    None means "keep ip_layout.json's address": a design whose platform has no ARM (an
    Alveo card: the host is the only master of the kernels) or a hand-off without the
    requested master has exactly one view, and ip_layout.json already holds it. A dict means
    the master exists; a CU missing from it is not reachable from that master at all.
    """
    try:
        segs = register_segments(path, master)
    except NoHandoff as e:
        print(f"hwh_map: {e} -- keeping ip_layout.json's addresses", file=sys.stderr)
        return None
    return segs if segs else None


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: hwh_map.py <kernel.xsa|.hwh> <master>")
    try:
        segs = register_segments(sys.argv[1], sys.argv[2])
    except NoHandoff as e:
        sys.exit(str(e))
    for inst, (b, h) in sorted(segs.items(), key=lambda kv: kv[1]):
        print(f"0x{b:010X}-0x{h:010X} {inst}")
