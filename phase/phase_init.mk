# Where this build runs (host or the build container) and with which toolchain:
# see misc/exec.mk. When the build is re-run elsewhere (RABS_FORWARD), nothing
# below -- nor the other phase files -- is read here.
include mk/misc/exec.mk
ifeq ($(RABS_FORWARD),)


include mk/misc/color.mk





############################## Setting up Project Variables ##############################
# Points to top directory of Git repository
MK_PATH := $(abspath $(lastword $(MAKEFILE_LIST)))
COMMON_REPO ?= $(shell bash -c 'export MK_PATH=$(MK_PATH); echo  $${MK_PATH%fpga/*}')
PWD = $(shell readlink -f .)

############################## Last-built app ##############################
# rabs records the app it last built here so a bare `make` -- in this tree or
# from the manifest wrapper -- targets that app instead of silently falling back
# to the built-in default and reporting on something nobody asked for.
#
# Deliberately relative: every entry point runs with the app dir as cwd (either
# `make` in app/ or `make -C .../app` from the manifest), and MAKEFILE_LIST is
# unreliable here because color.mk is included just above.
#
# Written in phase_app.mk once the app name is resolved -- see there for why it
# is only written when the user names an app explicitly.
RABS_LAST_APP     := .last_app
RABS_RECORDED_APP := $(strip $(shell cat $(RABS_LAST_APP) 2>/dev/null))
# Guarded: a bare `app ?=` with an empty value would still DEFINE app, which
# would then suppress the caller's own `app ?= <default>` fallback.
ifneq ($(RABS_RECORDED_APP),)
app ?= $(RABS_RECORDED_APP)
endif

__PL_SET__    := false
__AIE_SET__   := false
__HOST_SET__  := false
__PS_SET__    := false

__PLATFORM_SET__ := false

__ADVANCED_HLS__ :=

CP = cp -rf
ECHO = echo -e
RM = rm -f
RMDIR = rm -rf

EDITOR = subl
CAT = cat

VPP := v++



CPP_FLAGS :=
CPP_LDFLAGS  :=
CPP_FLAGS += -g -fsanitize=address

ARM_CPP_FLAGS := -D__ACC_ARM_BUILD__
ARM_LDFLAGS :=

VPP_LDFLAGS :=

AIE_FLAGS :=
AIE_LDFLAGS  :=


BINARY_CONTAINER_OBJS :=
AIE_CONTAINER_OBJS :=
HOST_OBJS :=
ARM_OBJS :=

AIE_PS_APP:=
AIE_PS_SRC:=

# Extra flags applied ONLY to the aie_ctrl / ps app link, on top of
# ARM_CPP_FLAGS.  Kept separate so an AIE app can ask for optimisation or
# threading without changing how the rest of the ARM code is built.
AIE_PS_CPP_FLAGS :=
AIE_PS_LDFLAGS :=

KERNEL_OBJS :=
GENERATED_KERNEL_OBJS :=

PROJECT_OBJS := mk


POST_COMPILE_SCRIPT = post_compile.sh


HOST_ARCH := x86
SYSROOT :=


NUM_CORES := $(shell nproc)

ifeq ($(shell [ $(NUM_CORES) -gt 32 ] && echo true || echo false), true)
  NUM_CORES := 32
endif



AIE_PLATFORM := /opt/xilinx/platforms/xilinx_vck5000_gen4x8_qdma_2_202220_1/xilinx_vck5000_gen4x8_qdma_2_202220_1.xpfm

PROJECT_PATH :=.



#TARGET :=




endif # RABS_FORWARD (misc/exec.mk)
