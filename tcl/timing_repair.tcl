# =============================================================================
# tcl/timing_repair.tcl -- post-route timing repair of one routed checkpoint (rabs TIMING_REPAIR)
#
#   vivado -mode batch -source timing_repair.tcl -tclargs <in.dcp> <out_dir> <threads> <steps_file>
#
# Opens <in.dcp>, then runs the commands of <steps_file> (one Tcl command per line, '#' comments)
# as a keep-best loop:
#   after each step   WNS better (or WNS equal and TNS better), WHS >= 0, fully routed
#                       -> keep it, write <out_dir>/best.dcp
#                     WNS or WHS worse, or routing broken -> reopen best.dcp
#                     otherwise (no change) -> carry on from the current design
#   stop as soon as WNS >= 0.
# Always writes, from best.dcp: route_status.rpt, final_timing.rpt, result.txt (key=value).
# Step helper: tr_reroute_critical [N] (see below).
# Lines of the log beginning "TIMING_REPAIR" are the summary (script/timing_repair.sh greps them).
# Exit: 0 = WNS >= 0, WHS >= 0, fully routed; 1 = not closed; 2 = error.
# =============================================================================
if {[llength $argv] != 4} {
  puts "usage: timing_repair.tcl <in.dcp> <out_dir> <threads> <steps_file>"; exit 2
}
lassign $argv in_dcp out_dir threads steps_file
set best_dcp [file join $out_dir best.dcp]
set t0 [clock seconds]
set_param general.maxThreads $threads

proc tr_log {msg} { puts "TIMING_REPAIR [clock format [clock seconds] -format %H:%M:%S] $msg"; flush stdout }
# the Design Timing Summary row: {WNS TNS WHS THS TPWS} (ns)
proc tr_timing {} {
  set r [report_timing_summary -quiet -no_detailed_paths -no_check_timing -no_header -return_string]
  set lines [split $r "\n"]
  set i [lsearch -regexp $lines {^\s*WNS\(ns\)\s+TNS\(ns\)}]
  if {$i < 0} { error "no Design Timing Summary in report_timing_summary" }
  set v [regexp -all -inline {\S+} [lindex $lines [expr {$i + 2}]]]
  return [list [lindex $v 0] [lindex $v 1] [lindex $v 4] [lindex $v 5] [lindex $v 9]]
}
# {routing_errors unrouted conflicts} from report_route_status
proc tr_route {} {
  set s [report_route_status -return_string]
  set e 0; set u 0; set c 0
  regexp {# of nets with routing errors[. ]*:\s*(\d+)} $s -> e
  regexp {# of unrouted nets[. ]*:\s*(\d+)} $s -> u
  regexp {# of nets with resource conflicts[. ]*:\s*(\d+)} $s -> c
  return [list $e $u $c]
}
# step helper: rip up and re-route the nets of the N worst setup paths delay-driven, then let a
# full route_design repair the rest (moves a design that phys_opt / tns_cleanup leave stuck)
proc tr_reroute_critical {{n 20}} {
  set nets [get_nets -quiet -of_objects [get_timing_paths -quiet -max_paths $n -nworst 1 -setup -slack_lesser_than 0]]
  set nets [get_nets -quiet $nets -filter {TYPE == SIGNAL && ROUTE_STATUS != INTRASITE}]
  if {[llength $nets] == 0} { puts "tr_reroute_critical: no failing nets"; return }
  puts "tr_reroute_critical: [llength $nets] nets of the $n worst paths"
  route_design -unroute -nets $nets
  route_design -delay -nets $nets
  route_design
}
proc tr_routed_ok {} { lassign [tr_route] e u c; expr {$e == 0 && $u == 0 && $c == 0} }

set steps {}
set fh [open $steps_file r]
foreach line [split [read $fh] "\n"] {
  set line [string trim $line]
  if {$line eq "" || [string index $line 0] eq "#"} continue
  lappend steps $line
}
close $fh

if {[catch {open_checkpoint $in_dcp} e]} { tr_log "ERROR open_checkpoint $in_dcp: $e"; exit 2 }
lassign [tr_timing] best_wns best_tns best_whs ths0 tpws0
set wns0 $best_wns; set whs0 $best_whs; set tns0 $best_tns
lassign [tr_route] re0 ru0 rc0
tr_log "start WNS $best_wns TNS $best_tns WHS $best_whs route_errors $re0 ([llength $steps] steps, dcp $in_dcp)"
write_checkpoint -force $best_dcp
set dirty 0 ;# the design in memory differs from best.dcp
set n 0; set kept 0
foreach s $steps {
  if {$best_wns >= 0} break
  incr n
  set ts [clock seconds]
  if {[catch {uplevel #0 $s} e]} {
    tr_log "step $n '$s' ERROR: $e -- reverting"
    close_design; open_checkpoint $best_dcp; set dirty 0
    continue
  }
  lassign [tr_timing] w t h th tp; set ok [tr_routed_ok]
  set dt [expr {[clock seconds] - $ts}]
  tr_log "step $n '$s' -> WNS $w TNS $t WHS $h routed_ok $ok (${dt}s)"
  if {$ok && $h >= 0 && ($w > $best_wns || ($w == $best_wns && $t > $best_tns))} {
    set best_wns $w; set best_whs $h; set best_tns $t; incr kept
    write_checkpoint -force $best_dcp; set dirty 0
    tr_log "step $n kept: best WNS $best_wns TNS $best_tns"
  } elseif {!$ok || $h < 0 || $w < $best_wns || ($w == $best_wns && $t < $best_tns)} {
    close_design; open_checkpoint $best_dcp; set dirty 0
    tr_log "step $n reverted to best WNS $best_wns"
  } else {
    set dirty 1
  }
}
if {$dirty} { close_design; open_checkpoint $best_dcp }

report_route_status -file [file join $out_dir route_status.rpt]
report_timing_summary -max_paths 10 -file [file join $out_dir final_timing.rpt]
lassign [tr_timing] w t h th tp
lassign [tr_route] re ru rc
set closed [expr {$w >= 0 && $h >= 0 && $tp >= 0 && $re == 0 && $ru == 0 && $rc == 0}]
set fh [open [file join $out_dir result.txt] w]
puts $fh "status=[expr {$closed ? "closed" : "not_closed"}]"
puts $fh "in_dcp=$in_dcp"
puts $fh "best_dcp=$best_dcp"
puts $fh "wns_before=$wns0"
puts $fh "tns_before=$tns0"
puts $fh "whs_before=$whs0"
puts $fh "wns_after=$w"
puts $fh "tns_after=$t"
puts $fh "whs_after=$h"
puts $fh "tpws_after=$tp"
puts $fh "route_errors=$re"
puts $fh "unrouted=$ru"
puts $fh "conflicts=$rc"
puts $fh "steps_run=$n"
puts $fh "steps_kept=$kept"
puts $fh "runtime_s=[expr {[clock seconds] - $t0}]"
close $fh
tr_log "final WNS $w TNS $t WHS $h route_errors $re unrouted $ru conflicts $rc -> [expr {$closed ? "CLOSED" : "NOT CLOSED"}] ([expr {[clock seconds] - $t0}]s)"
exit [expr {$closed ? 0 : 1}]
