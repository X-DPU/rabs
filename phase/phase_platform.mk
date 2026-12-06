# phase_platform.mk -- platform (device family) -> board -> component rules, under the app.
# Read at the end of phase_app.mk: after the app's kernel.mk (DEVICE, and BOARD when the app
# sets it), before phase_misc / phase_sw / phase_hw. Everything is fixed, nothing is detected:
#
#   BOARD                    the card: set by the app's kernel.mk or on the command line, else
#                            looked up in the table below from the Vitis platform (DEVICE)
#   mk/board/$(BOARD).mk     the board: includes its platform file, states its part, its
#                            components (RABS_COMPONENTS) and the facts of the shell it runs
#                            (RABS_SHELL_HOST_CTRL, RABS_SHELL_ENCRYPTED_IP)
#   mk/platform/<family>.mk  the device family, which is the build flow:
#                              ultrascale  pure FPGA (Alveo)       pl host     link -> xclbin
#                              versal      FPGA + ARM + AI Engine  pl arm aie  link -> xsa -> package
#                              zynq        FPGA + ARM (MPSoC)      pl arm      link -> xclbin
#   mk/component/<c>.mk      the rules a component needs, decided from the board's facts
#   the end of this file     rabs' behaviour from before, for whatever is still unset
# Every file sets with ?= (an app's kernel.mk and the command line override it); a board can
# also come from RABS_BOARD_MK=<file>. RABS_PLATFORM_FILES lists what was read. RABS_DEFINES
# (-DRABS_BOARD_<B> -DRABS_PLATFORM_<F> -DRABS_HAS_<C>...) is there for an app that wants it
# (CPP_FLAGS / ARM_CPP_FLAGS / VPP_FLAGS += $(RABS_DEFINES)); nothing adds it on its own.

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
BOARD ?= $(RABS_BOARD_OF.$(basename $(notdir $(strip $(DEVICE)))))

# ---- board (which includes its platform file), then the components' rules -----------------
RABS_BOARD_MK ?= $(if $(strip $(BOARD)),mk/board/$(strip $(BOARD)).mk)
ifneq ($(strip $(RABS_BOARD_MK)),)
include $(RABS_BOARD_MK)
endif
RABS_COMPONENTS ?= $(RABS_PLATFORM_COMPONENTS)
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

RABS_PLATFORM_FILES := $(filter mk/board/% mk/platform/% mk/component/% $(RABS_BOARD_MK),$(MAKEFILE_LIST))
RABS_DEFINES := $(strip $(shell echo '$(if $(strip $(BOARD)),-DRABS_BOARD_$(strip $(BOARD))) $(if $(RABS_PLATFORM),-DRABS_PLATFORM_$(RABS_PLATFORM)) $(foreach c,$(RABS_COMPONENTS),-DRABS_HAS_$(c))' | tr a-z A-Z))
