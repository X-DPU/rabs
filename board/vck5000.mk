# vck5000.mk -- AMD VCK5000: a Versal AI Core (xcvc1902) PCIe card, running the opendpu shell.
include mk/platform/versal.mk
RABS_BOARD_PART ?= xcvc1902-vsvd1760-2MP-e-S
RABS_COMPONENTS ?= $(RABS_PLATFORM_COMPONENTS) host
# The shell this card runs: the opendpu shell (fpga/ make shell in any SHELL_PROFILE, or the
# prebuilt X-DPU/opendpu_shell_release). Fixed for now: the stock
# xilinx_vck5000_gen4x8_qdma_2_202220_1 platform maps here too; the hook finds none of the
# opendpu cells there and changes nothing, and its links run without the IP cache.
#   The PCIe host reaches the kernel control interconnect too (the shell's host_m_axi): app
#   kernels are driven by the host driver as well as by the ARM (-> mk/component/arm.mk).
RABS_SHELL_HOST_CTRL    ?= 1
#   SHELL_PROFILE=enc ships the shell's IP sources as IEEE-1735 ciphertext (-> mk/component/pl.mk).
RABS_SHELL_ENCRYPTED_IP ?= 1
