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
    """the file holds no hardware hand-off (e.g. an Alveo platform's hw.xsa, or not a zip)"""


def _top_hwh(z):
    """The top-level hand-off of an XSA.

    A linked design's sysdef.xml names every hand-off with its place in the design: the top
    block design is the DEFAULT_BD whose DESIGN_HIERARCHY is a single instance (opendpu:
    project_1.hwh at 'dpu_platform_instance'); sub-designs sit deeper or are SCOPED/REFERENCE
    BDs. Without a sysdef (a platform XSA), the top BD is the root .hwh whose name prefixes
    the most other hand-off names (vitis_design.hwh before vitis_design_CIPS_0_0.hwh and the
    PS sub-BD bd_57a1_pspmc_0_0.hwh, which is larger); the size decides only a tie.
    """
    names = set(z.namelist())
    roots = [n for n in names if n.endswith('.hwh') and '/' not in n.strip('/')]
    if 'sysdef.xml' in names:
        sysdef = z.read('sysdef.xml').decode('utf-8', errors='replace')
        tops = []
        for f in re.finditer(r'<File\s+([^>]*)>', sysdef):
            a = dict(re.findall(r'(\w+)="([^"]*)"', f.group(1)))
            if a.get('Type') == 'HW_HANDOFF' and a.get('BD_TYPE') == 'DEFAULT_BD' \
                    and '/' not in a.get('DESIGN_HIERARCHY', '/') and a.get('Name') in names:
                tops.append(a['Name'])
        if len(tops) == 1:
            return tops[0]
    if not roots:
        all_hwh = [n for n in names if n.endswith('.hwh')]
        if not all_hwh:
            return None
        roots = all_hwh
    stems = [r[:-4] for r in roots]
    def prefixes(r):
        st = r[:-4]
        return sum(1 for o in stems if o != st and o.startswith(st + '_'))
    return max(roots, key=lambda r: (prefixes(r), z.getinfo(r).file_size))


def read_hwh(path):
    if path.endswith('.hwh'):
        return open(path, 'r', errors='replace').read()
    try:
        with zipfile.ZipFile(path) as z:
            top = _top_hwh(z)
            if top is None:
                raise NoHandoff(f"{path}: no .hwh inside")
            return z.read(top).decode('utf-8', errors='replace')
    except zipfile.BadZipFile:
        raise NoHandoff(f"{path}: not a zip archive (no hand-off)")


def register_segments(path, master):
    """{instance: (base, high)} of the REGISTER segments `master` can reach, one per cell.

    A cell with several register blocks is addressed through its control port: the segment
    on s_axi_control (any slave interface whose name contains 'control') wins; otherwise the
    lowest one, with a warning, since the base of such a cell is ambiguous.
    """
    hwh = read_hwh(path)
    rx = re.compile(r'<MEMRANGE\s+([^>]*)/>')
    attr = re.compile(r'(\w+)="([^"]*)"')
    found = {}
    for m in rx.finditer(hwh):
        a = dict(attr.findall(m.group(1)))
        if a.get('MASTERBUSINTERFACE') != master or a.get('MEMTYPE') != 'REGISTER':
            continue
        inst = a.get('INSTANCE', '')
        rng = (int(a['BASEVALUE'], 16), int(a['HIGHVALUE'], 16), a.get('SLAVEBUSINTERFACE', ''))
        if rng not in found.setdefault(inst, []):
            found[inst].append(rng)
    # MEMRANGE's INSTANCE is the cell's hierarchical path flattened with '_' (a CU that v++
    # places inside a hierarchy, e.g. hbmdpu's /VitisRegion/vadd_1, is "VitisRegion_vadd_1"),
    # while ip_layout.json names the CU "vadd_1": key every cell by the leaf of its MODULE
    # FULLNAME as well (a top-level cell's leaf is its INSTANCE, so nothing changes there)
    leaf = {}
    for m in re.finditer(r'<MODULE\s+([^>]*)>', hwh):
        a = dict(attr.findall(m.group(1)))
        if a.get('INSTANCE') and a.get('FULLNAME'):
            leaf[a['INSTANCE']] = a['FULLNAME'].rstrip('/').rsplit('/', 1)[-1]
    segs = {}
    for inst, rngs in found.items():
        ctrl = [r for r in rngs if 'control' in r[2].lower()]
        pick = min(ctrl or rngs)
        if len(rngs) > 1 and not ctrl:
            print(f"hwh_map: {inst} has {len(rngs)} register blocks on {master} and none is a control "
                  f"port -- using the lowest, 0x{pick[0]:X} ({pick[2]})", file=sys.stderr)
        segs[inst] = (pick[0], pick[1])
        short = leaf.get(inst, inst)
        if short != inst:
            if short in segs and segs[short] != segs[inst]:
                print(f"hwh_map: leaf name {short} is ambiguous on {master} -- use the full name {inst}",
                      file=sys.stderr)
            else:
                segs.setdefault(short, segs[inst])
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
