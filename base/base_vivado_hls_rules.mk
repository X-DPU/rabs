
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



#   - `$@` - The file name of the target of the rule.
#   - `$<` - The name of the first prerequisite.
#   - `$^` - The names of all the prerequisites, with spaces between them.
#   - `$?` - The names of all the prerequisites that are newer than the target, with spaces between them.

$(TEMP_DIR)/$(UPPER_DIR)/$(APP_DIR)/%.xo: $(UPPER_DIR)/$(APP_DIR)/%.cpp
	$(SET_APP_DIR)
	$(SET_KERNEL_NAME)
	$(SET_LOCAL_CONFIG_FILE)
	$(SET_TMP_LOCAL_CONFIG_FILE)

	@[ -e ${LOCAL_CONFIG_FILE} ] && { \
		echo found local config file ; \
	} || { \
	 	echo no local config file ; \
	}

	@${ECHO}  ${BLUE}$(KERNEL_NAME) in $(COMPILE_APP_DIR)${NC}
	mkdir -p $(TEMP_DIR)/$(COMPILE_APP_DIR)
	echo "$(VPP_FLAGS)" > $(TEMP_DIR)/$(COMPILE_APP_DIR)/cflags_ori
	mk/script/extract_cflags.sh $(TEMP_DIR)/$(COMPILE_APP_DIR)/cflags_ori $(TEMP_DIR)/$(COMPILE_APP_DIR)/cflags
	@rm -rf project_$(KERNEL_NAME)

	@# Vitis up to 2024.x: the standalone vitis_hls (its Tcl takes argv). From 2025.1 on there is no
	@# vitis_hls binary: the same Tcl runs under `vitis-run --mode hls --tcl`, which forwards no script
	@# arguments, so run_vitis_hls.tcl also reads them from the environment (RABS_HLS_*).
	@if command -v vitis_hls >/dev/null 2>&1; then \
		faketime '2021-01-01 00:00:00' vitis_hls mk/script/run_vitis_hls.tcl $(KERNEL_NAME) ${__HLS_DEVICE__} '$(<)' "$(TEMP_DIR)/$(COMPILE_APP_DIR)/cflags" '$@' "$(TEMP_DIR)" $(APP); \
	else \
		RABS_HLS_FUNC=$(KERNEL_NAME) RABS_HLS_PART=${__HLS_DEVICE__} RABS_HLS_SRC='$(<)' RABS_HLS_CFLAGS_FILE="$(TEMP_DIR)/$(COMPILE_APP_DIR)/cflags" \
		RABS_HLS_OUT='$(abspath $@)' RABS_HLS_BUILD="$(TEMP_DIR)" RABS_HLS_APP=$(APP) \
		vitis-run --mode hls --tcl mk/script/run_vitis_hls.tcl; \
	fi
	@test -f '$@' || { echo "rabs: HLS of $(KERNEL_NAME) wrote no $@"; exit 1; }
	#tempary not support configure file, $(VPP) $(VPP_FLAGS) -c -k $(KERNEL_NAME) --temp_dir $(TEMP_DIR)/$(COMPILE_APP_DIR)  -I '$(<D)' -o'$@' '$<' ;\
	#echo "$(COMPILE_APP_DIR)$(KERNEL_NAME)" > $(BUILD_DIR)/log_path/$(KERNEL_NAME)
	# driver reg-map header: keep a copy at the top of THIS kernel's hls_proj (each
	# hls proj gets its own x<kernel>_hw.h) instead of dumping a bare file in app/.
	# Free-running kernels (ap_ctrl_none, stream-only) have no s_axilite and so no
	# driver header at all -- not a build failure.
	@${CP}  hls_proj_${APP}_${KERNEL_NAME}/solution_${KERNEL_NAME}/impl/misc/drivers/${KERNEL_NAME}_*/src/x${KERNEL_NAME}_hw.h  hls_proj_${APP}_${KERNEL_NAME}/ 2>/dev/null || \
		${ECHO} "no s_axilite driver header for ${KERNEL_NAME} (free-running kernel)"

%.log: $(UPPER_DIR)/$(APP_DIR)/%.cpp
	$(SET_KERNEL_NAME)
	${EDITOR} $(TEMP_DIR)/$(shell cat $(BUILD_DIR)/log_path/${KERNEL_NAME})/${KERNEL_NAME}/vitis_hls.log





unexport LOCAL_CONFIG_FILE


unexport APP_SRC
unexport APP_OBJS
unexport APP_DIR
unexport APP_SRC_RMDIR
unexport APP_BINARY_CONTAINERS

