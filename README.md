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

One app tree builds for very different targets (the opendpu VCK5000 shell with its ARM, an
Alveo card without one, a VCK190 base platform). What differs per target is decided in layers,
read by `phase/phase_platform.mk` right after the app's `kernel.mk` picked the platform with
`DEVICE`; every layer sets with `?=`, so the app's `kernel.mk` and the command line still win.

| layer | file | holds |
|---|---|---|
| platform | `$(RABS_PLATFORM_MK)`, `<platform dir>/rabs_platform.mk`, `platform/<platform name>.mk` | the platform's facts: `RABS_BOARD`, `RABS_COMPONENTS`, `RABS_PLATFORM_HOST_CTRL`, `RABS_PLATFORM_ENCRYPTED_IP` |
| board | `board/<board>.mk` (`RABS_BOARD`, default from `xilinx_<board>_...`) | `RABS_BOARD_PART`, `RABS_BOARD_COMPONENTS` (pl, aie, arm, host) |
| components | `component/<c>.mk` for each of `RABS_COMPONENTS` | the rules a component needs, from the platform facts: `pl.mk` the link's IP cache, `arm.mk` the ARM-view address hook |
| defaults | `platform/default.mk` | rabs' behaviour from before the layering |

Facts available to every layer and to apps: `RABS_PLATFORM_XPFM`, `RABS_PLATFORM_DIR` (the
platform path), `RABS_PLATFORM_NAME`, `RABS_PLATFORM_ARM` (an ARM processor group in the
platform's `sw/*.spfm`), `RABS_PLATFORM_FILES` (what was read), and `RABS_DEFINES`
(`-DRABS_BOARD_<B> -DRABS_HAS_<C>...`, for an app that wants them: `CPP_FLAGS += $(RABS_DEFINES)`).

What the layers decide today:

| platform | board | components | link IP cache | ARM-view address hook |
|---|---|---|---|---|
| `opendpu_xrt` | vck5000 | pl aie arm host | off (encrypted shell IPs) | on (ARM and host both reach the kernels) |
| Alveo U50 / U55C / U250 / U280 | from the name | pl host | on | off |
| VCK190 / VMK180 base | from the name | pl aie arm / pl arm | on | off |
| stock VCK5000, a part number, unknown | from the name or none | from the board | on | off |

A new platform needs a file only when it differs from the defaults; a new card gets a
`board/<board>.mk`. Overrides: `RABS_ARM_CU_ADDR=0|1|auto`, `VPP_IP_CACHE=...`,
`RABS_BOARD=...`, `RABS_COMPONENTS=...`, `RABS_PLATFORM_MK=<file>`.
