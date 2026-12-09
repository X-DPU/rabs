# zynq.mk -- Zynq UltraScale+ MPSoC: FPGA + ARM (Cortex-A53).
# Build flow: v++ --link writes the xclbin's link stage, v++ --package the xclbin and the boot
# files; the ARM runs the app's program.
RABS_PLATFORM            ?= zynq
RABS_PLATFORM_COMPONENTS ?= pl arm
RABS_LINK_OUTPUT         ?= xclbin
