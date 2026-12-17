# arguments: argv (vitis_hls <script> args...) or, under `vitis-run --mode hls --tcl` (Vitis 2025.1+,
# which forwards no script arguments), the environment set by base_vivado_hls_rules.mk
proc rabs_arg {idx envname} {
    if {[info exists ::env($envname)] && $::env($envname) ne ""} { return $::env($envname) }
    if {[info exists ::argv] && [llength $::argv] > $idx} { return [lindex $::argv $idx] }
    error "run_vitis_hls.tcl: missing argument $idx ($envname)"
}
set hls_func     [rabs_arg 0 RABS_HLS_FUNC]
set part_name    [rabs_arg 1 RABS_HLS_PART]
set design_files [rabs_arg 2 RABS_HLS_SRC]
set cflags_file  [rabs_arg 3 RABS_HLS_CFLAGS_FILE]
set output_file  [rabs_arg 4 RABS_HLS_OUT]
set build_path   [rabs_arg 5 RABS_HLS_BUILD]
set app          [rabs_arg 6 RABS_HLS_APP]


set fileId [open "${cflags_file}" r]
set cflags [read $fileId]
close $fileId

open_project hls_proj_${app}_${hls_func} --reset
set_top ${hls_func}
add_files ${design_files} -cflags "${cflags}"


open_solution -flow_target=vitis  -reset "solution_${hls_func}"

#set_part {xcvc1902-vsvd1760-2MP-e-S}
set_part ${part_name}

create_clock -period "500MHz"

#config_compile -pipeline_loops 1

#csim_design
csynth_design
#cosim_design -trace_level none -rtl verilog -tool xsim
#export_design -flow impl
export_design -format xo -output ${output_file}
exit
