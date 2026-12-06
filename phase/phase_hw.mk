############################## Setting up Kernel Variables ##############################
# Kernel compiler global settings
VPP_FLAGS += -t $(TARGET) --platform $(DEVICE) --save-temps --verbose
ifneq ($(TARGET), hw)
	VPP_FLAGS += -g
endif

VPP_FLAGS += -I ./src/ --vivado.param general.maxThreads=${NUM_CORES} --vivado.synth.jobs ${NUM_CORES}
# Vivado IP cache for the link: VPP_IP_CACHE comes from mk/component/pl.mk (off for a board
# whose shell has encrypted IP sources: the VCK5000 with the opendpu shell) or the default
# --remote_ip_cache ./.rabs_ipcache (mk/phase/phase_platform.mk).
VPP_FLAGS += $(VPP_IP_CACHE)

# Kernel linker flags
ifneq ($(strip $(__ADVANCED_HLS__)$(__VPP_HLS__)),)
	# adhoc support for fixed clock (the link clock comes from kernel.cfg [clock])
	# VPP_LDFLAGS += --clock.defaultFreqHz $(FREQ)
else
	VPP_LDFLAGS += --kernel_frequency $(FREQ)
endif

# NoC determinism params; an app/platform may override (empty = v++ defaults)
RABS_NOC_PARAMS ?= --vivado.param noc.enableCompilerHiEffort=1 --vivado.param place.preplaceNoC=1
VPP_LDFLAGS += --vivado.param general.maxThreads=${NUM_CORES}  --vivado.impl.jobs ${NUM_CORES} $(RABS_NOC_PARAMS) --config ${DEFAULT_CFG}

# ARM-view address of every kernel control slave (mk/script/arm_cu_addr.tcl, a v++
# post-system-link hook). Where an ARM runs programs from kernel_table.h AND the host also
# reaches the kernel control interconnect (the opendpu shell), Vivado's automatic assignment
# gives a CU only one master's view and the 64 KB CUs end up host-only. RABS_ARM_CU_ADDR = 1 | 0
# comes from mk/component/arm.mk (on for an ARM board whose shell sets RABS_SHELL_HOST_CTRL:
# the VCK5000 with the opendpu shell); every other board links exactly as before.
ifeq ($(RABS_ARM_CU_ADDR),1)
ifneq ($(findstring userPostSysLinkOverlayTcl,$(VPP_LDFLAGS)),)
$(warning rabs: VPP_LDFLAGS already sets compiler.userPostSysLinkOverlayTcl; mk/script/arm_cu_addr.tcl not added)
else
VPP_LDFLAGS += --advanced.param compiler.userPostSysLinkOverlayTcl=$(abspath mk/script/arm_cu_addr.tcl)
endif
endif

# Package/link knobs (defaults = the opendpu flow):
#   XCLBIN_NAME          name of the xclbin package_from_xsa writes in $(BUILD_DIR)
#   PACKAGE_FLAGS        extra v++ -p flags
#   BASE_ADDRESS_HEADER  name of the CU base-address header extract_base_address writes
#   LINK_POST_CMD        shell command run after the v++ link wrote kernel.xsa (e.g. patch its PDI)
XCLBIN_NAME         ?= opendpu_kernel.xclbin
PACKAGE_FLAGS       ?= --package.boot_mode=ospi
BASE_ADDRESS_HEADER ?= opendpu_base_address.h
LINK_POST_CMD       ?=



.PHONY: xo
xo: $(BINARY_CONTAINER_OBJS)
	@${ECHO} "build all xo:" $(BINARY_CONTAINER_OBJS)


$(BUILD_DIR)/kernel.xsa: $(BINARY_CONTAINER_OBJS) $(AIE_CONTAINER_OBJS)
	$(VPP) $(VPP_FLAGS) -l $(VPP_LDFLAGS) --temp_dir $(TEMP_DIR)  -o'$(BUILD_DIR)/kernel.xsa' $(BINARY_CONTAINER_OBJS) $(AIE_CONTAINER_OBJS)
	$(LINK_POST_CMD)





.PHONY: package_from_xsa
package_from_xsa: $(BUILD_DIR)/$(XCLBIN_NAME)


$(BUILD_DIR)/$(XCLBIN_NAME):  $(BUILD_DIR)/kernel.xsa
	@${ECHO} $(BINARY_CONTAINER_OBJS)
	$(VPP) -p $(BUILD_DIR)/kernel.xsa $(AIE_CONTAINER_OBJS) --temp_dir $(TEMP_DIR)  -t $(TARGET) --platform $(DEVICE) -o $(BUILD_DIR)/$(XCLBIN_NAME)  --package.out_dir $(PACKAGE_OUT)  $(PACKAGE_FLAGS)
	./mk/script/extract_xclbin.sh  $(BUILD_DIR)/$(XCLBIN_NAME)  $(BUILD_DIR)

$(BUILD_DIR)/ip_layout.json:  $(BUILD_DIR)/$(XCLBIN_NAME)
	./mk/script/extract_xclbin.sh  $(BUILD_DIR)/$(XCLBIN_NAME)  $(BUILD_DIR)

.PHONY: extract_base_address
extract_base_address: $(APP_PATH)/$(APP)/$(BASE_ADDRESS_HEADER)  $(APP_PATH)/$(APP)/kernel_table.h $(APP_PATH)/$(APP)/opendpu_app_host_map.h

# host (PCIe BAR2) view of the app's CUs, for the opendpu host driver (the RDMA endpoint
# since the stack left the shell); copied to ../release, where driver/Makefile looks, only
# when the design has host-visible CUs (an ARM-only platform yields an empty map).
.PHONY: $(APP_PATH)/$(APP)/opendpu_app_host_map.h
$(APP_PATH)/$(APP)/opendpu_app_host_map.h: $(BUILD_DIR)/kernel.xsa
	./mk/script/host_map.py $(BUILD_DIR)/kernel.xsa $(BUILD_DIR)/opendpu_app_host_map.h
	cp $(BUILD_DIR)/opendpu_app_host_map.h $(APP_PATH)/$(APP)/opendpu_app_host_map.h
	@if grep -q '^#define SEG_' $(BUILD_DIR)/opendpu_app_host_map.h; then mkdir -p ../release && cp $(BUILD_DIR)/opendpu_app_host_map.h ../release/opendpu_app_host_map.h; fi


# ARM-view addresses from the linked hand-off (falls back to ip_layout.json when the design
# has no ARM master: see mk/script/hwh_map.py)
.PHONY: $(APP_PATH)/$(APP)/$(BASE_ADDRESS_HEADER)
$(APP_PATH)/$(APP)/$(BASE_ADDRESS_HEADER): $(BUILD_DIR)/ip_layout.json $(BUILD_DIR)/kernel.xsa
	echo ${APP_PATH}/$(APP)
	./mk/script/base_address.py --xsa $(BUILD_DIR)/kernel.xsa $(BUILD_DIR)/ip_layout.json  $(BUILD_DIR)/$(BASE_ADDRESS_HEADER)
	cp  $(BUILD_DIR)/$(BASE_ADDRESS_HEADER) $(APP_PATH)/$(APP)/$(BASE_ADDRESS_HEADER)


.PHONY: $(APP_PATH)/$(APP)/kernel_table.h
# ARM (M_AXI_FPD) view of the CUs, taken from the hand-off -- ip_layout.json holds the host
# view now that the PCIe host reaches the control interconnect too (doc/secure-shell.md 6.4)
$(APP_PATH)/$(APP)/kernel_table.h: $(BUILD_DIR)/ip_layout.json $(BUILD_DIR)/kernel.xsa
	./mk/script/kernel_table.py --xsa $(BUILD_DIR)/kernel.xsa $(BUILD_DIR)/ip_layout.json $(BUILD_DIR)/kernel_table.h
	cp $(BUILD_DIR)/kernel_table.h $(APP_PATH)/$(APP)/kernel_table.h

.PHONY: xsa_bitstream
xsa_bitstream: $(BUILD_DIR)/kernel.xsa


############################## Setting Rules for Binary Containers (Building Kernels) ##############################
$(BUILD_DIR)/kernel.xclbin:  $(BINARY_CONTAINER_OBJS) $(AIE_CONTAINER_OBJS)
	@${ECHO} $(BINARY_CONTAINER_OBJS)
# the flow is the platform's (mk/platform/<family>.mk: versal -> xsa, ultrascale / zynq ->
# xclbin); without a board the old choice (AI Engine app -> xsa, PL app -> xclbin) stays
ifeq ($(RABS_LINK_OUTPUT), xsa)
	$(VPP) $(VPP_FLAGS) -l $(VPP_LDFLAGS) --temp_dir $(TEMP_DIR)  -o'$(BUILD_DIR)/kernel.xsa' $(BINARY_CONTAINER_OBJS) $(AIE_CONTAINER_OBJS)
	$(VPP) -p $(BUILD_DIR)/kernel.xsa $(AIE_CONTAINER_OBJS) --temp_dir $(TEMP_DIR)  -t $(TARGET) --platform $(DEVICE) -o $(BUILD_DIR)/kernel.xclbin  --package.out_dir $(PACKAGE_OUT)  --package.boot_mode=ospi

else ifeq ($(RABS_LINK_OUTPUT), xclbin)
	$(VPP) $(VPP_FLAGS) -l $(VPP_LDFLAGS) --temp_dir $(TEMP_DIR)  -o'$(BUILD_DIR)/kernel.link.xclbin' $(BINARY_CONTAINER_OBJS)
	$(VPP) -p $(BUILD_DIR)/kernel.link.xclbin --temp_dir $(TEMP_DIR) -t $(TARGET) --platform $(DEVICE) --package.out_dir $(PACKAGE_OUT) -o $(BUILD_DIR)/kernel.xclbin
else

endif

	cp $(TEMP_DIR)/reports/link/imp/impl_1_full_util_routed.rpt    ${BUILD_DIR}/report/  | true
	cp $(TEMP_DIR)/reports/link/imp/impl_1_kernel_util_routed.rpt  ${BUILD_DIR}/report/  | true
	cat $(TEMP_DIR)/link/vivado/vpl/runme.log |  grep scaled\ frequency >   ${BUILD_DIR}/clock.log | true





.PHONY: build
build: check-vitis  $(BINARY_CONTAINERS)

.PHONY: xclbin
xclbin: build


