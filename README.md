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
