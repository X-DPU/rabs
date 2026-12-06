# phase_platform.mk -- platform -> board -> component rules, under the app.
# Read at the end of phase_app.mk: after the app's kernel.mk (which picks the platform with
# DEVICE, and whose settings win over everything here), before phase_misc / phase_sw / phase_hw.
#
# Every layer file sets with ?= (the first value wins, so the app's kernel.mk and the command
# line still override) and may add defines or flags with +=. Most specific first:
#   1. platform    the Vitis platform the app links against (DEVICE)
#        RABS_PLATFORM_XPFM  the .xpfm: DEVICE when it is a path, else the name looked up the way
#                            v++ does (PLATFORM_REPO_PATHS, /opt/xilinx/platforms,
#                            $XILINX_VITIS/base_platforms); empty for a part number / unknown name
#        RABS_PLATFORM_DIR   the platform path;  RABS_PLATFORM_NAME  e.g. opendpu_xrt
#        RABS_PLATFORM_ARM   1 when its sw/*.spfm has an ARM processor group (cpuType cortex-a*)
#      setup files: $(RABS_PLATFORM_MK) (explicit), $(RABS_PLATFORM_DIR)/rabs_platform.mk (shipped
#      next to the .xpfm by the platform owner), mk/platform/$(RABS_PLATFORM_NAME).mk (kept here).
#      They state the platform's facts: RABS_BOARD, RABS_COMPONENTS, RABS_PLATFORM_HOST_CTRL (the
#      PCIe host also reaches the kernel control interconnect), RABS_PLATFORM_ENCRYPTED_IP (the
#      platform's IP sources are IEEE-1735 ciphertext).
#   2. board       the card: mk/board/$(RABS_BOARD).mk -> RABS_BOARD_PART, RABS_BOARD_COMPONENTS.
#                  RABS_BOARD defaults to the AMD platform naming xilinx_<board>_...
#   3. components  RABS_COMPONENTS (default: what the board has, minus the ARM when the platform
#                  declares no ARM processor): mk/component/<c>.mk for each of pl aie arm host --
#                  the rules that component needs, decided from the platform facts.
#   4. defaults    mk/platform/default.mk: rabs' behaviour from before this layering.
# RABS_PLATFORM_FILES lists what was read. RABS_DEFINES (-DRABS_BOARD_<B> -DRABS_HAS_<C>...) is
# there for an app to add (CPP_FLAGS / ARM_CPP_FLAGS / VPP_FLAGS += $(RABS_DEFINES)); nothing
# adds it on its own. Settings consumed by kernel.mk's own includes while it is read
# (ARM_SYSROOT in mk/lib/ps.mk) cannot come from here: give them in kernel.mk or on the command line.

# ---- 1. platform -------------------------------------------------------------------------
ifeq ($(origin RABS_PLATFORM_XPFM),undefined)
RABS_PLATFORM_XPFM := $(firstword $(if $(filter %.xpfm,$(DEVICE)),$(wildcard $(DEVICE)),$(foreach d,$(subst :, ,$(PLATFORM_REPO_PATHS)) /opt/xilinx/platforms $(XILINX_VITIS)/base_platforms,$(wildcard $(d)/$(DEVICE)/$(DEVICE).xpfm))))
endif
RABS_PLATFORM_DIR  ?= $(patsubst %/,%,$(dir $(RABS_PLATFORM_XPFM)))
RABS_PLATFORM_NAME ?= $(if $(RABS_PLATFORM_XPFM),$(basename $(notdir $(RABS_PLATFORM_XPFM))),$(strip $(DEVICE)))
ifeq ($(origin RABS_PLATFORM_ARM),undefined)
RABS_PLATFORM_ARM := $(if $(RABS_PLATFORM_XPFM),$(if $(shell grep -ls 'cpuType="cortex-a' $(RABS_PLATFORM_DIR)/sw/*.spfm $(RABS_PLATFORM_DIR)/sw/*/*.spfm 2>/dev/null),1))
endif
RABS_PLATFORM_SETUP := $(wildcard $(RABS_PLATFORM_MK) $(if $(RABS_PLATFORM_DIR),$(RABS_PLATFORM_DIR)/rabs_platform.mk) mk/platform/$(RABS_PLATFORM_NAME).mk)
ifneq ($(RABS_PLATFORM_SETUP),)
include $(RABS_PLATFORM_SETUP)
endif

# ---- 2. board ----------------------------------------------------------------------------
RABS_BOARD ?= $(if $(filter xilinx_%,$(RABS_PLATFORM_NAME)),$(word 2,$(subst _, ,$(RABS_PLATFORM_NAME))))
RABS_BOARD_FILE := $(wildcard mk/board/$(RABS_BOARD).mk)
ifneq ($(RABS_BOARD_FILE),)
include $(RABS_BOARD_FILE)
endif

# ---- 3. components -----------------------------------------------------------------------
RABS_COMPONENTS ?= $(if $(RABS_PLATFORM_XPFM),$(if $(RABS_PLATFORM_ARM),$(RABS_BOARD_COMPONENTS),$(filter-out arm,$(RABS_BOARD_COMPONENTS))),$(RABS_BOARD_COMPONENTS))
RABS_COMPONENT_FILES := $(wildcard $(foreach c,$(RABS_COMPONENTS),mk/component/$(c).mk))
ifneq ($(RABS_COMPONENT_FILES),)
include $(RABS_COMPONENT_FILES)
endif

# ---- 4. defaults -------------------------------------------------------------------------
include mk/platform/default.mk

RABS_PLATFORM_FILES := $(RABS_PLATFORM_SETUP) $(RABS_BOARD_FILE) $(RABS_COMPONENT_FILES) mk/platform/default.mk
ifeq ($(origin RABS_DEFINES),undefined)
RABS_DEFINES := $(strip $(shell echo '$(if $(RABS_BOARD),-DRABS_BOARD_$(RABS_BOARD)) $(foreach c,$(RABS_COMPONENTS),-DRABS_HAS_$(c))' | tr a-z A-Z))
endif
