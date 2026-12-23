#!/bin/bash
# Smoke test of the build container: tool versions, a real synth -> place ->
# route -> bitstream run on a tiny design, a Vitis HLS C synthesis, and a
# PetaLinux project creation. Usage: smoke.sh [part]   (run via build.sh test)
set -u
PART=${1:-}
T=$(mktemp -d "${TMPDIR:-/tmp}/smoke.XXXXXX"); cd "$T"
fail=0
step() { printf '%-34s ' "$1"; shift; if "$@" >"$T/step.log" 2>&1; then echo OK; else echo FAIL; tail -15 "$T/step.log" | sed 's/^/    /'; fail=1; fi; }

echo "user=$(id -un) uid=$(id -u) host=$(hostname) os=$(lsb_release -ds)"
echo "XILINX_VIVADO=${XILINX_VIVADO:-unset}  PETALINUX=${PETALINUX:-unset}"
echo "XILINXD_LICENSE_FILE=$XILINXD_LICENSE_FILE"

step "vivado -version"        vivado -version
# Vitis HLS: `vitis_hls` up to 2024.x, `vitis-run --mode hls` from 2025.1 on
if command -v vitis_hls >/dev/null; then HLS=(vitis_hls -f); step "vitis_hls -version" vitis_hls -version
else HLS=(vitis-run --mode hls --tcl); step "vitis-run (hls) present" bash -c 'command -v vitis-run'; fi
step "v++ --version"          v++ --version
step "xsct"                   xsct -eval 'puts ok'
step "bootgen"                bash -c 'bootgen -help | head -3'
step "aiecompiler --version"  aiecompiler --version

cat > t.v <<'V'
module smoke(input wire clk, input wire d, output reg q);
  always @(posedge clk) q <= d;
endmodule
V
# the part: the argument, else the first installed one of a few small/common ones
cat > t.tcl <<T
set part "$PART"
if {\$part eq ""} {
    foreach c {xc7a35tcpg236-1 xczu3eg-sbva484-1-e xcku5p-ffvb676-2-e xcvu9p-flga2104-2-e xcvc1902-vsvd1760-2MP-e-S} {
        if {[llength [get_parts -quiet \$c]]} { set part \$c; break }
    }
    if {\$part eq ""} { set part [lindex [get_parts] 0] }
}
set f [open part.txt w]; puts \$f \$part; close \$f
read_verilog t.v
synth_design -top smoke -part \$part
create_clock -period 10 [get_ports clk]
set_property SEVERITY Warning [get_drc_checks NSTD-1]
set_property SEVERITY Warning [get_drc_checks UCIO-1]
opt_design
place_design
route_design
if {[string match -nocase *versal* [get_property FAMILY [get_parts \$part]]]} {
    write_device_image -force smoke.pdi
} else {
    write_bitstream -force smoke.bit
}
T
step "vivado synth..bitstream" bash -c 'vivado -mode batch -nojournal -log v.log -source t.tcl && { test -s smoke.bit || test -s smoke.pdi; }'
PART=$(cat part.txt 2>/dev/null); echo "    part: ${PART:-?}  image: $(ls smoke.bit smoke.pdi 2>/dev/null | tr '\n' ' ')"

mkdir hls && cat > hls/f.cpp <<'C'
int f(int a, int b) { return a * b + 1; }
C
cat > hls/run.tcl <<T
open_project -reset p
set_top f
add_files f.cpp
open_solution -reset s
set_part $PART
create_clock -period 10
csynth_design
exit
T
step "HLS csynth (${HLS[0]})"  bash -c 'cd hls && "$@" run.tcl && ls p/s/syn/verilog/*.v' hls "${HLS[@]}"

if [ -n "${PETALINUX:-}" ]; then
    step "petalinux-create project" bash -c 'petalinux-create -t project --template versal -n plnx && test -d plnx/project-spec'
fi
cd /; rm -rf "$T"
[ $fail -eq 0 ] && echo "SMOKE: ALL OK" || echo "SMOKE: FAILURES"
exit $fail
