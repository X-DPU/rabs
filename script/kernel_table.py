#!/usr/bin/env python3
import json
import argparse
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from hwh_map import master_view

def parse_base_address(raw):
    """Return an int, or None when the IP has no addressable control port.

    Free-running kernels (ap_ctrl_none, no s_axilite) have no AXI4-Lite port, and
    ip_layout.json reports m_base_address as 'not_used' for them. The old code did
    base_address[2:] assuming a '0x' prefix, which turned 'NOT_USED' into 'T_USED'
    and emitted the non-literal 0xT_USED.
    """
    if raw is None:
        return None
    text = str(raw).strip()
    try:
        return int(text, 16) if text.lower().startswith("0x") else int(text, 10)
    except ValueError:
        return None


def resolve_entries(json_data, xsa=None, master="M_AXI_FPD"):
    """([(name, address)], [(name, why)], view) for the CUs of ip_layout.json.

    IPs with no addressable control port are left out on purpose: a free-running kernel must
    never be started from software, so an accidental lookup should fail loudly in
    find_ip_entry_by_name() rather than hand back a bogus address.
    The ARM runs this table through /dev/mem, so on a platform with an ARM the address must be
    the ARM's (M_AXI_FPD) view. ip_layout.json carries whichever view v++ chose -- the host's
    on the opendpu shell, where the PCIe host also reaches the control interconnect -- so when
    the linked design's hand-off has the master, the address comes from there (hwh_map.py).
    A design without it (no ARM, e.g. an Alveo card) keeps ip_layout.json's address: the only
    view there is. view = the master used, or None for ip_layout.json.
    """
    segs = master_view(xsa, master) if xsa else None
    entries, left_out = [], []
    for entry in json_data["ip_layout"]["m_ip_data"]:
        name = entry["m_name"]
        address = parse_base_address(entry.get("m_base_address"))
        if address is None:
            left_out.append((name, f"no addressable control port: {name} (m_base_address={entry.get('m_base_address')})"))
            continue
        if segs is not None:
            inst = name.split(":")[-1]
            if inst not in segs:
                left_out.append((name, f"no {master} address in the linked design: {name} (host view 0x{address:X})"))
                continue
            address = segs[inst][0]
        entries.append((name, address))
    return entries, left_out, (master if segs is not None else None)


def generate_header(input_json, output_header, xsa=None, master="M_AXI_FPD"):
    # Load the JSON data from the input file
    with open(input_json, 'r') as file:
        json_data = json.load(file)

    entries, left_out, view = resolve_entries(json_data, xsa, master)

    # Prepare the header file content
    header_content = """
#ifndef __KERNEL_TABLE_H__
#define __KERNEL_TABLE_H__

#include <stdint.h>
#include <string.h>


// Define the structure for each IP entry
typedef struct {
    const char *name;
    uint64_t base_address;
} ip_entry_t;

// Define all entries based on the JSON data
static ip_entry_t ip_entries[] = {
"""
    for name, address in entries:
        header_content += f'    {{"{name}", 0x{address:X}}},\n'

    for name, why in left_out:
        header_content += f'    // omitted, {why}\n'

    header_content += """
};

// Define the number of entries for traversal
#define IP_ENTRY_COUNT (sizeof(ip_entries) / sizeof(ip_entry_t))

// Function to find an IP entry by name
static ip_entry_t* find_ip_entry_by_name(const char *name) {
    for (int i = 0; i < IP_ENTRY_COUNT; i++) {
        if (strcmp(ip_entries[i].name, name) == 0) {
            return &ip_entries[i];
        }
    }
    return NULL; // Return NULL if no match is found
}

"""
    # One #define <CU>_BASE per addressable CU too, for code that wants a compile-time
    # constant (e.g. "krnl_vadd:vadd_1" -> VADD_1_BASE). Same addresses as the table above:
    # on an ARM platform the ARM view, never ip_layout.json's host view.
    src = f"{view} view from the linked design" if view else "ip_layout.json"
    header_content += f"\n// compile-time base address of each compute unit ({src})\n"
    for name, address in entries:
        sym = re.sub(r"[^A-Za-z0-9]", "_", name.split(":")[-1]).upper()
        header_content += f"#define {sym}_BASE 0x{address:X}ULL\n"

    header_content += """
#endif // __IP_TABLE_H__
"""

    # Write the content to the specified output file
    with open(output_header, "w") as file:
        file.write(header_content)

    print(f"Header file '{output_header}' generated successfully! (addresses: {src})")

if __name__ == "__main__":
    # Set up argument parsing
    parser = argparse.ArgumentParser(description="Generate a C header file from a JSON IP layout.")
    parser.add_argument("input_json", help="Path to the input JSON file containing the IP layout.")
    parser.add_argument("output_header", help="Path to the output C header file.")
    parser.add_argument("--xsa", help="linked design (kernel.xsa or .hwh): take the addresses of --master from it when the design has that master")
    parser.add_argument("--master", default="M_AXI_FPD", help="master whose view to use (default M_AXI_FPD = the ARM)")

    args = parser.parse_args()

    # Generate the header file using the provided arguments
    generate_header(args.input_json, args.output_header, args.xsa, args.master)
