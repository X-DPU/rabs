# versal.mk -- Versal: FPGA + ARM (Cortex-A72) + AI Engine (Versal AI Core; a Versal Prime
# board drops aie in its board file).
# Build flow: v++ --link writes kernel.xsa (the hand-off: PDI, address map, device tree input),
# v++ --package adds the AI Engine graph and writes the xclbin; the ARM runs the app's .arm.app.
RABS_PLATFORM            := versal
RABS_PLATFORM_COMPONENTS := pl arm aie
RABS_LINK_OUTPUT         ?= xsa
