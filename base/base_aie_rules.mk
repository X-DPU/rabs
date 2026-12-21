
APP_DIR = $(subdir)


#AIE_FLAG += --platform=/opt/xilinx/platforms/xilinx_vck5000_gen4x8_qdma_2_202220_1/xilinx_vck5000_gen4x8_qdma_2_202220_1.xpfm




AIE_CONTAINER_OBJS += $(TEMP_DIR)/$(UPPER_DIR)/$(APP_DIR)/libadf.a

PROJECT_OBJS += $(UPPER_DIR)/$(APP_DIR)

AIE_PS_APP += $(TEMP_DIR)/$(UPPER_DIR)/$(APP_DIR)/${APP}.aie_ctrl.app

AIE_PS_SRC += $(UPPER_DIR)/$(APP_DIR)/src/graph.cpp
AIE_PS_SRC += $(UPPER_DIR)/$(APP_DIR)/Work/ps/c_rts/aie_control_xrt.cpp
# aiecompiler 2026.1 writes the control code with the graph's own include paths
# (#include "src/kernels.h", relative to the graph directory it ran in)
AIE_PS_CPP_FLAGS += -I $(UPPER_DIR)/$(APP_DIR)

$(TEMP_DIR)/$(UPPER_DIR)/$(APP_DIR)/${APP}.ps.app: ${AIE_PS_SRC}
	@${ECHO} ${RED} "start compile arm program" ${NC}
	$(ARM_CXX) $(ARM_CPP_FLAGS) $(AIE_PS_CPP_FLAGS) $^ $(ARM_LDFLAGS) $(AIE_PS_LDFLAGS) -o $@



$(UPPER_DIR)/$(APP_DIR)/Work/ps/c_rts/aie_control_xrt.cpp:  ${AIE_CONTAINER_OBJS}



$(TEMP_DIR)/$(UPPER_DIR)/$(APP_DIR)/libadf.a: $(UPPER_DIR)/$(APP_DIR)/src/*.cpp
	@${ECHO} $(dir $(patsubst %/,%, $(dir $<)))
	make -C ./$(dir $(patsubst %/,%, $(dir $<))) -f ../../mk/base/base_aie_rules.mk  aie_compile AIE_FLAGS="${AIE_FLAGS}" AIE_PLATFORM="${AIE_PLATFORM}" -j1
	mkdir -p $(TEMP_DIR)/$(dir $(patsubst %/,%, $(dir $<)))
	@cp  $(dir $(patsubst %/,%, $(dir $<)))/libadf.a  $@




## reserved for debug
#- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
#Clean build products
inner_aie_clean:
	-@rm -rf .Xil .ipcache vivado* *.xpe *.txt *.log
	-@rm -rf Work libadf.a
	-@rm -rf x86simulator_output aiesimulator_output xnwOut .AIE_SIM_CMD_LINE_OPTIONS pl_sample_count* *.html ISS_RPC_SERVER_PORT

#- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
#Compile AIE code
# aiecompiler 2026.1 inserts loop pragmas on its own at the default --xlopt=1 (chess_prepare_for_pipelining,
# chess_flatten_loop, chess_loop_range: 1979 in the 90 distinct tile programs of jev_e2e). 2022.1 inserts none, and the help text of
# both says "--xlopt=2 only". The inserted pragmas make wrong hardware code while x86sim stays exact (jev_e2e: every
# answer wrong; the same source is exact without them) or stop the compile ("Mist is unable to flatten", jev_layer0).
# So: only the pragmas written in the source. AIE_ANNOTATE_PRAGMA=true gives the tool's default back.
AIE_ANNOTATE_PRAGMA ?= false
AIE_XLOPT_FLAGS ?= --Xxloptstr=-annotate-pragma=$(AIE_ANNOTATE_PRAGMA)

aie_compile: libadf.a

libadf.a: src/*
	@echo ${AIE_FLAGS}
	@echo "INFO:- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -"
	@echo "INFO:Running aiecompiler for hw..."
	@rm -rf Work libadf.a
	@mkdir -p Work
	@# aiecompiler keeps a file open per tile (guidance JSONs): with a 1024 open-file soft limit (tmux) aieir_be
	@# segfaults on a large graph after the core compiles. Raise the soft limit to the hard one for this run.
	@ulimit -n $$(ulimit -Hn) 2>/dev/null; aiecompiler --target=hw --include="." --platform=${AIE_PLATFORM} --include="src" ${AIE_XLOPT_FLAGS} ${AIE_FLAGS} --workdir=./Work src/graph.cpp

aie_compile_x86:
	@echo "INFO:- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -"
	@echo "INFO:Running aiecompiler for x86sim..."
	@rm -rf Work libadf.a
	@mkdir -p Work
	@aiecompiler --target=x86sim --include="src" --include="../common" --workdir=./Work src/graph.cpp

#- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
#Simulate AIE code
aie_simulate:
	@echo "INFO:- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -"
	@echo "INFO:Running aiesimulator..."
	@aiesimulator --pkg-dir=./Work --profile

aie_simulate_x86:
	@echo "INFO:- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -"
	@echo "INFO:Running x86simulator..."
	@x86simulator --pkg-dir=./Work



unexport APP_SRC
unexport APP_OBJS
unexport APP_DIR
unexport APP_SRC_RMDIR
unexport APP_BINARY_CONTAINERS

