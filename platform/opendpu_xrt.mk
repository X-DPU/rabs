# opendpu_xrt.mk -- the opendpu VCK5000 shell platform (fpga/ make shell in any SHELL_PROFILE,
# or the prebuilt X-DPU/opendpu_shell_release): the platform's facts. The rules that follow
# from them live with the components (mk/component/arm.mk, mk/component/pl.mk).
RABS_BOARD      ?= vck5000
RABS_COMPONENTS ?= pl aie arm host
# The PCIe host reaches the kernel control interconnect too (the shell's host_m_axi): app
# kernels are driven by the host driver as well as by the ARM.
RABS_PLATFORM_HOST_CTRL ?= 1
# SHELL_PROFILE=enc ships the shell's IP sources as IEEE-1735 ciphertext; every profile has
# this platform name, so the platform counts as encrypted.
RABS_PLATFORM_ENCRYPTED_IP ?= 1
