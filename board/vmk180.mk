# vmk180.mk -- AMD VMK180 evaluation board: Versal Prime (xcvm1802), embedded; no AI Engine.
include mk/platform/versal.mk
RABS_BOARD_PART ?= xcvm1802-vsva2197-2MP-e-S
RABS_COMPONENTS ?= $(filter-out aie,$(RABS_PLATFORM_COMPONENTS))
