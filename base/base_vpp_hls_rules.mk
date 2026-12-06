
# HLS kernels with the unified v++ flow (Vitis 2023.2+): v++ -c --mode hls --config <hls.cfg>.
# Selected by pl_rules.mk when the app sets __VPP_HLS__ = true. Same convention as
# base_hls_rules.mk: every <dir>/<kernel>.cpp is one kernel whose top function is <kernel>.
#
#   __HLS_DEVICE__   part (required), e.g. xcv80-lsva4737-2MHP-e-S
#   FREQ             kernel clock in MHz
#   HLS_CFLAGS       extra syn.cflags; the -I/-D of VPP_FLAGS are passed too (made absolute)
#   <kernel>.ini     optional, appended to the generated hls.cfg (e.g. syn.directive.* lines)
#
# Outputs: $(TEMP_DIR)/<dir>/<kernel>.xo, its HLS run in $(TEMP_DIR)/<dir>/<kernel>/
# (hls.cfg, hls.log, hls/), and the register map x<kernel>_hw.h copied to $(BUILD_DIR).

APP_DIR = $(subdir)

APP_SRC = $(wildcard $(UPPER_DIR)/$(APP_DIR)/*.cpp)
APP_SRC_RMDIR = $(patsubst $(UPPER_DIR)/$(APP_DIR)/%, %,$(APP_SRC))
APP_OBJS = $(patsubst %.cpp, %,$(APP_SRC_RMDIR))
APP_BINARY_CONTAINERS = $(patsubst %, $(TEMP_DIR)/$(UPPER_DIR)/$(APP_DIR)/%.xo,$(APP_OBJS))

BINARY_CONTAINER_OBJS += $(APP_BINARY_CONTAINERS)
KERNEL_OBJS += $(APP_OBJS)

GENERATED_KERNEL_OBJS += $(APP_BINARY_CONTAINERS)

VPP_FLAGS +=  -I $(UPPER_DIR)/$(APP_DIR)
CPP_FLAGS +=  -I $(UPPER_DIR)/$(APP_DIR)
ARM_CPP_FLAGS +=  -I $(UPPER_DIR)/$(APP_DIR)


PROJECT_OBJS += $(UPPER_DIR)/$(APP_DIR)


SET_APP_DIR = $(eval COMPILE_APP_DIR=$(dir $<))
SET_KERNEL_NAME = $(eval KERNEL_NAME=$(patsubst $(dir $<)%.cpp,%, $<))
SET_LOCAL_CONFIG_FILE = $(eval LOCAL_CONFIG_FILE=$(patsubst %.cpp,%.ini, $<))


$(TEMP_DIR)/$(UPPER_DIR)/$(APP_DIR)/%.xo: $(UPPER_DIR)/$(APP_DIR)/%.cpp
	$(SET_APP_DIR)
	$(SET_KERNEL_NAME)
	$(SET_LOCAL_CONFIG_FILE)
	@test -n "$(__HLS_DEVICE__)" || { echo "rabs: __VPP_HLS__ needs __HLS_DEVICE__ (the part)"; exit 2; }
	@${ECHO}  ${BLUE}$(KERNEL_NAME) in $(COMPILE_APP_DIR) "(v++ --mode hls)"${NC}
	mkdir -p $(TEMP_DIR)/$(COMPILE_APP_DIR)$(KERNEL_NAME) $(BUILD_DIR)
	echo "$(VPP_FLAGS)" > $(TEMP_DIR)/$(COMPILE_APP_DIR)cflags_ori
	mk/script/extract_cflags.sh $(TEMP_DIR)/$(COMPILE_APP_DIR)cflags_ori $(TEMP_DIR)/$(COMPILE_APP_DIR)cflags
	@flags=; for f in $$(sed -E 's/-I +/-I/g' $(TEMP_DIR)/$(COMPILE_APP_DIR)cflags) -I$(<D); do \
	   case "$$f" in -I/*) flags="$$flags $$f";; -I*) flags="$$flags -I$$(realpath -m $${f#-I})";; *) flags="$$flags $$f";; esac; \
	 done; \
	 { echo "part=$(__HLS_DEVICE__)"; \
	   echo "[hls]"; \
	   echo "flow_target=vitis"; \
	   echo "package.output.format=xo"; \
	   echo "package.output.file=$(abspath $@)"; \
	   echo "clock=$(FREQ)MHz"; \
	   echo "syn.file=$(abspath $<)"; \
	   echo "syn.cflags=$$flags $(HLS_CFLAGS)"; \
	   echo "syn.top=$(KERNEL_NAME)"; \
	   [ -e $(LOCAL_CONFIG_FILE) ] && cat $(LOCAL_CONFIG_FILE); true; \
	 } > $(TEMP_DIR)/$(COMPILE_APP_DIR)$(KERNEL_NAME)/hls.cfg
	@rm -f $@
	cd $(TEMP_DIR)/$(COMPILE_APP_DIR)$(KERNEL_NAME) && $(VPP) -c --mode hls --config hls.cfg --work_dir hls > hls.log 2>&1 \
	   || { tail -30 hls.log; echo "rabs: HLS of $(KERNEL_NAME) FAILED -- $(TEMP_DIR)/$(COMPILE_APP_DIR)$(KERNEL_NAME)/hls.log"; exit 1; }
	@test -f $@ || { echo "rabs: HLS of $(KERNEL_NAME) wrote no $@"; exit 1; }
	@# register map for the driver code; free-running kernels (no s_axilite) have none
	@unzip -o -j -q $@ "*/x$(KERNEL_NAME)_hw.h" -d $(BUILD_DIR) 2>/dev/null \
	   && echo "x$(KERNEL_NAME)_hw.h -> $(BUILD_DIR)" || echo "no s_axilite driver header for $(KERNEL_NAME)"


unexport LOCAL_CONFIG_FILE


unexport APP_SRC
unexport APP_OBJS
unexport APP_DIR
unexport APP_SRC_RMDIR
unexport APP_BINARY_CONTAINERS
