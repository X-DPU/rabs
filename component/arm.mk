# arm.mk -- a Cortex-A running Linux and the app's .arm.app, which reaches the kernels through
# kernel_table.h / the device tree: rules that depend on the board's shell.
#
# ARM-view kernel addresses. When the shell also lets the PCIe host reach the kernel control
# interconnect (RABS_SHELL_HOST_CTRL = 1 in its rabs_shell.mk), Vivado's automatic address assignment gives a
# kernel only one master's view: the 64 KB CUs end up host-only and the ARM takes an SError on
# the host address (opendpu, 2026-10-26). mk/script/arm_cu_addr.tcl then assigns both views
# after the system link. Without a host path the automatic assignment is right: nothing to do.
RABS_ARM_CU_ADDR ?= $(if $(filter 1,$(strip $(RABS_SHELL_HOST_CTRL))),1,0)
