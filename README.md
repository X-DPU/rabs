# Rule-Based Accelerator Building System for Vitis


## Dependency



#### 1. install graphviz

```bash
sudo apt install -y graphviz libgraphviz-dev python3-pip
pip install graphviz
pip install numpy
```

#### 2. install faketime (Xilinx timestamp 2022 overflow bug)

```
sudo apt install -y faketime wmctrl opencl-headers
```

#### 3. install vitis dependencies:

```
sudo ${install_path}/Vitis/${version}/scripts/installLibs.sh
```

## Notes

__UNDER CONSTRUCTION__


__EXAMPLE COMMING SOON__

## Platform -> board -> components -> app

One app tree builds for different devices. What differs is fixed in layers (nothing is
detected), read by `phase/phase_platform.mk` right after the app's `kernel.mk`:

| layer | file | holds |
|---|---|---|
| platform | `platform/ultrascale.mk`, `platform/versal.mk`, `platform/zynq.mk` | the device family, which is the build flow, and the components it brings |
| board | `board/<board>.mk` (includes its platform file) | the part and the board's components |
| shell | `rabs_shell.mk` next to the shell's `.xpfm`, written by the shell's own build | what that shell needs from the link: `RABS_SHELL_HOST_CTRL = 1` (the PCIe host also reaches the kernel control interconnect), `RABS_SHELL_IP_CACHE = 0` (no Vivado IP cache) |
| components | `component/pl.mk`, `component/arm.mk` | the rules a component needs, decided from the shell's facts |
| app | `app/<app>/kernel.mk` | everything above can be overridden here (all layers set with `?=`) |

| platform | devices | components | `RABS_LINK_OUTPUT` (generic `build` flow) |
|---|---|---|---|
| ultrascale | pure FPGA: Alveo U50 / U55C / U250 / U280 | pl host | `xclbin`: link to kernel.link.xclbin, package |
| versal | FPGA + ARM + AI Engine: VCK5000, VCK190 (VMK180: no aie) | pl arm aie (+ host on a PCIe card) | `xsa`: link to kernel.xsa, package with the AIE graph |
| zynq | FPGA + ARM: ZCU102, ZCU104 | pl arm | `xclbin` |

The board comes from `RABS_BOARD` (set it in `kernel.mk` or on the command line) or, by
default, from a fixed table of the Vitis platforms this tree uses (`opendpu_xrt` and the stock
VCK5000 -> vck5000, the Alveo and base platforms -> their card); an unknown board is an error.
A new card needs a `board/<board>.mk` that includes its platform file; a new Vitis platform
needs a line in the table or a `RABS_BOARD`. A shell without a `rabs_shell.mk` declares no
facts and links with main's flags; the opendpu secure shell writes one (`fpga/make_shell.sh`),
so only it gets the ARM-view address hook (`component/arm.mk`, `RABS_ARM_CU_ADDR`) and, as its
encrypted profile, no IP cache (`component/pl.mk`, `VPP_IP_CACHE`).

App knobs: `RABS_COMPONENTS_EXTRA += x` adds a component (`RABS_COMPONENTS` replaces the
list), `RABS_ADD_DEFINES = 1` adds `-DRABS_BOARD_<B> -DRABS_PLATFORM_<F> -DRABS_HAS_<C>...` to
CPP_FLAGS, ARM_CPP_FLAGS and VPP_FLAGS. Values are stripped (a trailing `# comment` is fine) and
checked: `RABS_ARM_CU_ADDR` is 1 or 0, `RABS_LINK_OUTPUT` is xsa or xclbin. Also available:
`RABS_PLATFORM`, `RABS_COMPONENTS`, `RABS_BOARD_PART`, `RABS_PLATFORM_FILES` (what was read).

## Post-route timing repair (`TIMING_REPAIR`, opt-in)

Default off (`TIMING_REPAIR ?= 0`): the v++ link rule is exactly the plain link.

With `TIMING_REPAIR=1`, when the v++ link (`$(BUILD_DIR)/kernel.xsa`) fails **only because no
implementation run met timing** (`[VPL 60-704] ... none of the implementation runs can meet timing`
with `--vivado.impl.strategies`, or a single run's `design did not meet timing`, found in
`$(TEMP_DIR)/link/vivado/vpl/vivado.log` of that link), rabs

1. runs `script/timing_repair.sh $(TEMP_DIR)`: reads every `impl_*` run's final WNS/WHS, opens the best
   run's newest routed checkpoint (`dr_routed_timing.dcp`, else `*_postroute_physopt.dcp`, `*_routed.dcp`)
   and runs `tcl/timing_repair.tcl`, a keep-best loop over a step list (`phys_opt_design` directives,
   `route_design -tns_cleanup`): a step is kept only if WNS improves (or TNS at equal WNS) with WHS >= 0
   and the route intact, otherwise the design goes back to the best checkpoint; it stops at WNS >= 0;
2. if the result closes timing (WNS, WHS, TPWS >= 0, 0 routing errors), reruns the same v++ link with
   `--reuse_impl $(TIMING_REPAIR_DIR)/best.dcp` (v++ only writes the device image and the fixed XSA),
   then `LINK_POST_CMD`.

The relink drops `--vivado.impl.strategies` from `VPP_LDFLAGS`: with it, v++ 2026.1 `--reuse_impl` writes the
fixed XSA to `link/vivado/vpl/` and never produces `-o kernel.xsa` (although it logs "Created").
`--reuse_impl` reruns only the vpl step (open the dcp, timing check, `write_device_image` ->
`link/int/system.pdi` + `system.bif`, `write_hw_platform`), rtdgen and xclbinutil -- about 8 min.

Any other link failure, or a repair that does not close timing, fails the build as before.
Output: `$(TEMP_DIR)/timing_repair/{best.dcp,repair.log,final_timing.rpt,route_status.rpt,result.txt}`;
one line per repair (run, WNS before -> after) in `$(BUILD_DIR)/timing_repair.log`.

| knob | default | |
|---|---|---|
| `TIMING_REPAIR` | `0` | `1` = repair a link that failed timing |
| `TIMING_REPAIR_STEPS` | see `script/timing_repair.sh` | Tcl commands separated by `;` (no single quotes) |
| `TIMING_REPAIR_THREADS` | `$(NUM_CORES)` | Vivado `general.maxThreads` of the repair |
| `TIMING_REPAIR_DIR` | `$(TEMP_DIR)/timing_repair` | repair output |
| `TIMING_REPAIR_LOG` | `$(BUILD_DIR)/timing_repair.log` | one-line results |
| `REUSE_IMPL_LDFLAGS` | | extra v++ flags of the `--reuse_impl` relink |

Standalone: `make timing_repair` (repair only, on the runs in `$(TEMP_DIR)`);
`make link_reuse_impl [DCP=<routed dcp>]` (v++ link `--reuse_impl`, then `LINK_POST_CMD`).
