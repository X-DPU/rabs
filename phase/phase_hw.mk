# Skipped when the build is re-run elsewhere (see misc/exec.mk).
ifeq ($(RABS_FORWARD),)
############################## Setting up Kernel Variables ##############################
# Kernel compiler global settings
VPP_FLAGS += -t $(TARGET) --platform $(DEVICE) --save-temps --verbose
ifneq ($(TARGET), hw)
	VPP_FLAGS += -g
endif

VPP_FLAGS += -I ./src/ --vivado.param general.maxThreads=${NUM_CORES} --vivado.synth.jobs ${NUM_CORES}
# Vivado IP cache for the link: VPP_IP_CACHE comes from mk/component/pl.mk (off when the shell's
# rabs_shell.mk says RABS_SHELL_IP_CACHE = 0) or the default --remote_ip_cache ./.rabs_ipcache
# (mk/phase/phase_platform.mk).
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
# comes from mk/component/arm.mk (on for an ARM board whose shell's rabs_shell.mk sets
# RABS_SHELL_HOST_CTRL = 1: the opendpu secure shell); every other board links exactly as before.
# v++ has one slot for this hook: when the app already fills it (VPP_FLAGS, VPP_LDFLAGS or an
# [advanced] param= line of its kernel.cfg), the app's hook wins and rabs says so.
RABS_APP_POSTLINK_HOOK := $(strip $(findstring userPostSysLinkOverlayTcl,$(VPP_FLAGS) $(VPP_LDFLAGS)) $(if $(wildcard $(DEFAULT_CFG)),$(shell grep -l userPostSysLinkOverlayTcl $(DEFAULT_CFG) 2>/dev/null)))
ifeq ($(RABS_ARM_CU_ADDR),1)
ifneq ($(RABS_APP_POSTLINK_HOOK),)
$(warning rabs: the app sets compiler.userPostSysLinkOverlayTcl ($(RABS_APP_POSTLINK_HOOK)); mk/script/arm_cu_addr.tcl not added -- call it from that hook for the ARM-view addresses)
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


# Post-route timing repair (opt-in; default off = the plain link above, unchanged):
#   TIMING_REPAIR=1        when the v++ link fails ONLY because no implementation run met timing
#                          ([VPL 60-704] "none of the implementation runs can meet timing", or a
#                          single run's "design did not meet timing"), run script/timing_repair.sh
#                          on the best run's routed checkpoint (keep-best loop of phys_opt_design /
#                          route_design -tns_cleanup); when that closes timing (WNS, WHS, TPWS >= 0,
#                          fully routed), rerun the same v++ link with --reuse_impl <best.dcp>
#                          (packaging only), then LINK_POST_CMD. Any other link failure fails as before.
#   TIMING_REPAIR_STEPS    the step list, Tcl commands separated by ';' (default: script/timing_repair.sh)
#   TIMING_REPAIR_THREADS  Vivado threads of the repair (default NUM_CORES)
#   TIMING_REPAIR_DIR      output: best.dcp repair.log final_timing.rpt route_status.rpt result.txt
#   TIMING_REPAIR_LOG      one line per repair (run, WNS before/after, result) is appended here
#   REUSE_IMPL_LDFLAGS     extra v++ flags of the --reuse_impl relink
# The --reuse_impl relink drops --vivado.impl.strategies from VPP_LDFLAGS: with it, v++ 2026.1 writes
# the fixed XSA to link/vivado/vpl/ instead of link/int/ and then reports "Created kernel.xsa"
# without writing it (ocl_util.tcl generate_fixed_hw_platform, multi-strategy branch).
# Standalone:
#   make timing_repair                 repair only, on the implementation runs in TEMP_DIR
#   make link_reuse_impl [DCP=<dcp>]   v++ link --reuse_impl <dcp> (default TIMING_REPAIR_DIR/best.dcp)
#                                      -> kernel.xsa, then LINK_POST_CMD
TIMING_REPAIR         ?= 0
TIMING_REPAIR_STEPS   ?=
TIMING_REPAIR_THREADS ?= $(NUM_CORES)
TIMING_REPAIR_DIR     ?= $(TEMP_DIR)/timing_repair
TIMING_REPAIR_LOG     ?= $(BUILD_DIR)/timing_repair.log
REUSE_IMPL_LDFLAGS    ?=
DCP                   ?= $(TIMING_REPAIR_DIR)/best.dcp

# drop flag $(2) and the word after it from the word list $(1) (also the $(2)=value form)
_rabs_drop_opt = $(if $(1),$(if $(filter $(2),$(firstword $(1))),$(call _rabs_drop_opt,$(wordlist 3,$(words $(1)),$(1)),$(2)),$(filter-out $(2)=%,$(firstword $(1))) $(call _rabs_drop_opt,$(wordlist 2,$(words $(1)),$(1)),$(2))))
VPP_LINK_REUSE_CMD = $(VPP) $(VPP_FLAGS) -l $(strip $(call _rabs_drop_opt,$(VPP_LDFLAGS),--vivado.impl.strategies)) --temp_dir $(TEMP_DIR)  -o'$(BUILD_DIR)/kernel.xsa' $(BINARY_CONTAINER_OBJS) $(AIE_CONTAINER_OBJS) --reuse_impl
VPP_LINK_CMD = $(VPP) $(VPP_FLAGS) -l $(VPP_LDFLAGS) --temp_dir $(TEMP_DIR)  -o'$(BUILD_DIR)/kernel.xsa' $(BINARY_CONTAINER_OBJS) $(AIE_CONTAINER_OBJS)
TIMING_REPAIR_CMD = TIMING_REPAIR_STEPS='$(TIMING_REPAIR_STEPS)' TIMING_REPAIR_THREADS=$(TIMING_REPAIR_THREADS) \
	TIMING_REPAIR_LOG=$(TIMING_REPAIR_LOG) ./mk/script/timing_repair.sh $(TEMP_DIR) --out $(TIMING_REPAIR_DIR)

ifneq ($(strip $(TIMING_REPAIR)),1)
$(BUILD_DIR)/kernel.xsa: $(BINARY_CONTAINER_OBJS) $(AIE_CONTAINER_OBJS)
	$(VPP) $(VPP_FLAGS) -l $(VPP_LDFLAGS) --temp_dir $(TEMP_DIR)  -o'$(BUILD_DIR)/kernel.xsa' $(BINARY_CONTAINER_OBJS) $(AIE_CONTAINER_OBJS)
	$(LINK_POST_CMD)
else
$(BUILD_DIR)/kernel.xsa: $(BINARY_CONTAINER_OBJS) $(AIE_CONTAINER_OBJS)
	@mkdir -p $(TEMP_DIR) $(BUILD_DIR) && touch $(TEMP_DIR)/.rabs_link_start
	$(VPP_LINK_CMD) || { \
	  TIMING_REPAIR_LOG=$(TIMING_REPAIR_LOG) ./mk/script/timing_repair.sh $(TEMP_DIR) --check-link-failure $(TEMP_DIR)/.rabs_link_start || exit 1; \
	  $(TIMING_REPAIR_CMD) || exit 1; \
	  echo "TIMING_REPAIR: relink with --reuse_impl $(TIMING_REPAIR_DIR)/best.dcp" | tee -a $(TIMING_REPAIR_LOG); \
	  $(VPP_LINK_REUSE_CMD) $(TIMING_REPAIR_DIR)/best.dcp $(REUSE_IMPL_LDFLAGS) || exit 1; \
	  test -f $(BUILD_DIR)/kernel.xsa || { echo "TIMING_REPAIR: v++ --reuse_impl wrote no $(BUILD_DIR)/kernel.xsa"; exit 1; }; }
	$(LINK_POST_CMD)
endif

.PHONY: timing_repair link_reuse_impl
timing_repair:
	$(TIMING_REPAIR_CMD)

link_reuse_impl: $(BINARY_CONTAINER_OBJS) $(AIE_CONTAINER_OBJS)
	@test -f $(DCP) || { echo "link_reuse_impl: no checkpoint $(DCP) (make timing_repair, or DCP=<routed dcp>)"; exit 1; }
	$(VPP_LINK_REUSE_CMD) $(DCP) $(REUSE_IMPL_LDFLAGS)
	@test -f $(BUILD_DIR)/kernel.xsa || { echo "link_reuse_impl: v++ --reuse_impl wrote no $(BUILD_DIR)/kernel.xsa"; exit 1; }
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
extract_base_address: $(APP_PATH)/$(APP)/$(BASE_ADDRESS_HEADER)  $(APP_PATH)/$(APP)/kernel_table.h $(BUILD_DIR)/opendpu_app_host_map.h

# host (PCIe BAR2) view of the app's CUs, for the opendpu host driver (the RDMA endpoint
# since the stack left the shell). It stays in $(BUILD_DIR) -- a file in the app's source tree
# is untracked there and would mark the app version dirty -- and goes to ../release, where
# driver/Makefile and make_release.sh look, only when the design has host-visible CUs.
.PHONY: $(BUILD_DIR)/opendpu_app_host_map.h
$(BUILD_DIR)/opendpu_app_host_map.h: $(BUILD_DIR)/kernel.xsa
	./mk/script/host_map.py $(BUILD_DIR)/kernel.xsa $(BUILD_DIR)/opendpu_app_host_map.h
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
	$(LINK_POST_CMD)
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



endif # RABS_FORWARD (misc/exec.mk)
