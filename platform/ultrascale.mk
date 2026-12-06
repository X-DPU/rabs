# ultrascale.mk -- UltraScale+ (the Alveo cards): pure FPGA under a PCIe host.
# Build flow: v++ --link writes the xclbin's link stage (kernel.link.xclbin), v++ --package the
# xclbin that the host's XRT loads. No ARM program, no AI Engine graph.
RABS_PLATFORM            ?= ultrascale
RABS_PLATFORM_COMPONENTS ?= pl host
RABS_LINK_OUTPUT         ?= xclbin
