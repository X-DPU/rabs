# Skipped when the build is re-run elsewhere (see misc/exec.mk).
ifeq ($(RABS_FORWARD),)
############################## Setting up Host Variables ##############################
#Include Required Host Source Files

include mk/phase/phase_host.mk
include mk/phase/phase_arm.mk
include mk/phase/phase_aie.mk




endif # RABS_FORWARD (misc/exec.mk)
