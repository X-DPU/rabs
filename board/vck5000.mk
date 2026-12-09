# vck5000.mk -- AMD VCK5000: a Versal AI Core (xcvc1902) PCIe card.
include mk/platform/versal.mk
RABS_BOARD_PART ?= xcvc1902-vsvd1760-2MP-e-S
RABS_COMPONENTS ?= $(RABS_PLATFORM_COMPONENTS) host
# The facts of the shell the card runs (host path into the kernels, IP cache) come from the
# shell itself: its build writes rabs_shell.mk next to the platform (mk/phase/phase_platform.mk).
