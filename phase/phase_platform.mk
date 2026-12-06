# phase_platform.mk -- platform (device family) -> board -> component rules, under the app.
# Read at the end of phase_app.mk: after the app's kernel.mk (DEVICE, and RABS_BOARD when the
# app sets it), before phase_misc / phase_sw / phase_hw. Everything is fixed, nothing is detected:
#
#   RABS_BOARD               the card: set by the app's kernel.mk or on the command line, else
#                            looked up in the table below from the Vitis platform (DEVICE)
#   rabs_shell.mk            the facts of the shell, written by the shell's own build next to its
#                            .xpfm (RABS_SHELL_MK overrides the path): RABS_SHELL_HOST_CTRL = 1
#                            when the PCIe host also reaches the kernel control interconnect,
#                            RABS_SHELL_IP_CACHE = 0 when the link must not use the IP cache.
#                            A shell without the file declares neither.
#   mk/board/$(RABS_BOARD).mk  the board: includes its platform file, states its part and its
#                            components (RABS_COMPONENTS)
#   mk/platform/<family>.mk  the device family, which is the build flow:
#                              ultrascale  pure FPGA (Alveo)       pl host     link -> xclbin
#                              versal      FPGA + ARM + AI Engine  pl arm aie  link -> xsa -> package
#                              zynq        FPGA + ARM (MPSoC)      pl arm      link -> xclbin
#   mk/component/<c>.mk      the rules a component needs, decided from the shell's facts
#   the end of this file     rabs' behaviour from before, for whatever is still unset
#
# Every file sets with ?= (an app's kernel.mk and the command line override it). An app adds
# components with RABS_COMPONENTS_EXTRA (RABS_COMPONENTS itself replaces the list), and gets
# -DRABS_BOARD_<B> -DRABS_PLATFORM_<F> -DRABS_HAS_<C>... in CPP_FLAGS, ARM_CPP_FLAGS and
# VPP_FLAGS with RABS_ADD_DEFINES = 1. RABS_PLATFORM_FILES lists the files that were read.

ifneq ($(origin RABS_COMPONENTS),undefined)
$(info rabs: RABS_COMPONENTS set by the app ($(strip $(RABS_COMPONENTS))) replaces the board's list; RABS_COMPONENTS_EXTRA adds to it)
endif

# ---- which board: fixed table of the Vitis platforms this tree builds for ----------------
RABS_BOARD_OF.opendpu_xrt                           := vck5000
RABS_BOARD_OF.xilinx_vck5000_gen4x8_qdma_2_202220_1 := vck5000
RABS_BOARD_OF.xilinx_vck190_base_202210_1           := vck190
RABS_BOARD_OF.xilinx_vck190_base_dfx_202210_1       := vck190
RABS_BOARD_OF.xilinx_vmk180_base_202210_1           := vmk180
RABS_BOARD_OF.xilinx_u55c_gen3x16_xdma_3_202210_1   := u55c
RABS_BOARD_OF.xilinx_u280_gen3x16_xdma_1_202211_1   := u280
RABS_BOARD_OF.xilinx_u280_xdma_201920_3             := u280
RABS_BOARD_OF.xilinx_u250_gen3x16_xdma_3_1_202020_1 := u250
RABS_BOARD_OF.xilinx_u250_gen3x16_xdma_4_1_202210_1 := u250
RABS_BOARD_OF.xilinx_u50_gen3x16_xdma_201920_3      := u50
RABS_BOARD ?= $(RABS_BOARD_OF.$(basename $(notdir $(strip $(DEVICE)))))
RABS_BOARD := $(strip $(RABS_BOARD))

# ---- the shell's facts, then the board (which includes its platform file) ----------------
RABS_SHELL_MK ?= $(if $(filter %.xpfm,$(strip $(DEVICE))),$(dir $(strip $(DEVICE)))rabs_shell.mk)
ifneq ($(wildcard $(strip $(RABS_SHELL_MK))),)
include $(strip $(RABS_SHELL_MK))
endif
RABS_BOARD_MK ?= $(if $(RABS_BOARD),mk/board/$(RABS_BOARD).mk)
ifneq ($(strip $(RABS_BOARD_MK)),)
ifeq ($(wildcard $(strip $(RABS_BOARD_MK))),)
$(error rabs: RABS_BOARD='$(RABS_BOARD)' has no board file $(strip $(RABS_BOARD_MK)) (boards: $(basename $(notdir $(wildcard mk/board/*.mk)))))
endif
include $(strip $(RABS_BOARD_MK))
endif

# ---- components and their rules ----------------------------------------------------------
RABS_COMPONENTS ?= $(RABS_PLATFORM_COMPONENTS)
RABS_COMPONENTS := $(strip $(RABS_COMPONENTS) $(RABS_COMPONENTS_EXTRA))
RABS_COMPONENT_FILES := $(wildcard $(foreach c,$(RABS_COMPONENTS),mk/component/$(c).mk))
ifneq ($(RABS_COMPONENT_FILES),)
include $(RABS_COMPONENT_FILES)
endif

# ---- defaults: the behaviour before boards and platforms ----------------------------------
RABS_ARM_CU_ADDR ?= 0
VPP_IP_CACHE     ?= --remote_ip_cache ./.rabs_ipcache
# without a platform file the generic build rule keeps its old choice: an AI Engine app links
# to kernel.xsa, a PL app to kernel.link.xclbin
RABS_LINK_OUTPUT ?= $(if $(filter true,$(__AIE_SET__)),xsa,$(if $(filter true,$(__PL_SET__)),xclbin))

# values from a makefile keep the blanks before a trailing '# comment': strip, then check
RABS_ARM_CU_ADDR := $(strip $(RABS_ARM_CU_ADDR))
RABS_LINK_OUTPUT := $(strip $(RABS_LINK_OUTPUT))
VPP_IP_CACHE     := $(strip $(VPP_IP_CACHE))
ifneq ($(filter-out 0 1,$(RABS_ARM_CU_ADDR)),)
$(error rabs: RABS_ARM_CU_ADDR='$(RABS_ARM_CU_ADDR)': use 1 or 0)
endif
ifneq ($(filter-out xsa xclbin,$(RABS_LINK_OUTPUT)),)
$(error rabs: RABS_LINK_OUTPUT='$(RABS_LINK_OUTPUT)': use xsa or xclbin)
endif

RABS_PLATFORM_FILES := $(filter mk/board/% mk/platform/% mk/component/% $(strip $(RABS_BOARD_MK)) $(strip $(RABS_SHELL_MK)),$(MAKEFILE_LIST))
RABS_DEFINES := $(strip $(shell echo '$(if $(RABS_BOARD),-DRABS_BOARD_$(RABS_BOARD)) $(if $(RABS_PLATFORM),-DRABS_PLATFORM_$(RABS_PLATFORM)) $(foreach c,$(RABS_COMPONENTS),-DRABS_HAS_$(c))' | tr a-z A-Z))
ifeq ($(strip $(RABS_ADD_DEFINES)),1)
CPP_FLAGS     += $(RABS_DEFINES)
ARM_CPP_FLAGS += $(RABS_DEFINES)
VPP_FLAGS     += $(RABS_DEFINES)
endif
