#!/usr/bin/env bash
# =============================================================================
# script/timing_repair.sh -- post-route timing repair of a failed v++ link (rabs TIMING_REPAIR)
#
#   timing_repair.sh <temp_dir> [--out DIR] [--threads N] [--steps-file F] [--run R | --dcp D]
#   timing_repair.sh <temp_dir> --check-link-failure <stamp>
#       exit 0 if the v++ link that ran after <stamp> failed because no implementation run met
#       timing (vivado.log of the link: [VPL 60-704] "none of the implementation runs can meet
#       timing", or "design did not meet timing" of a single run); 3 for any other failure
#
# Looks at every implementation run of the link in <temp_dir>
# (<temp_dir>/link/vivado/vpl/prj/prj.runs/impl_*), reads each run's final WNS/WHS from its
# newest timing summary report, picks the best run (highest WNS among runs with WHS >= 0) and
# its newest routed checkpoint (dr_routed_timing.dcp -- written by v++'s in-run timing check --
# then *_postroute_physopt.dcp, *_routed.dcp), and runs tcl/timing_repair.tcl on a copy of the
# design: a keep-best loop of phys_opt_design / route_design -tns_cleanup steps.
#
# Output in <temp_dir>/timing_repair/ (or --out): best.dcp, repair.log, final_timing.rpt,
# route_status.rpt, result.txt (key=value, plus run= and run_report_wns=).
# Exit 0 only if best.dcp has WNS >= 0, WHS >= 0, TPWS >= 0 and is fully routed.
#
# Environment (the make knobs of phase/phase_hw.mk):
#   TIMING_REPAIR_STEPS    the step list: Tcl commands separated by ';' (default: below)
#   TIMING_REPAIR_THREADS  Vivado general.maxThreads (default 32)
#   TIMING_REPAIR_LOG      append the one-line result here (optional)
#   VIVADO                 the vivado binary (default: vivado on PATH)
# =============================================================================
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TCL="$HERE/../tcl/timing_repair.tcl"

DEFAULT_STEPS="phys_opt_design -directive AggressiveExplore;\
route_design -tns_cleanup;\
phys_opt_design -directive AlternateReplication;\
route_design -directive AggressiveExplore -tns_cleanup;\
phys_opt_design -directive AggressiveFanoutOpt;\
phys_opt_design -directive AggressiveExplore;\
route_design -tns_cleanup;\
phys_opt_design -directive Explore;\
phys_opt_design -critical_cell_opt -rewire -critical_pin_opt;\
tr_reroute_critical 20;\
route_design -tns_cleanup"

usage() { sed -n '2,30p' "$0" >&2; exit 2; }
[ $# -ge 1 ] || usage
TMP=$(readlink -f "$1"); shift
LOG="${TIMING_REPAIR_LOG:-}"
say() { echo "$*"; [ -z "$LOG" ] || echo "[$(date '+%F %T')] $*" >> "$LOG"; }

if [ "${1:-}" = --check-link-failure ]; then
  stamp="${2:?--check-link-failure <stamp>}"
  vlog="$TMP/link/vivado/vpl/vivado.log"
  # v++ appends to vivado.log when it reruns in the same temp dir (--reuse_impl, --from_step):
  # look only at the last Vivado session in it, i.e. the link that just failed
  pat='none of the implementation runs can meet timing|design did not meet timing[^.]*'
  hit=""
  if [ -f "$vlog" ] && [ "$vlog" -nt "$stamp" ]; then
    hit=$(awk '/^# Vivado v/ { s = "" } { s = s $0 "\n" } END { printf "%s", s }' "$vlog" | grep -m1 -oE "$pat" || true)
  fi
  if [ -n "$hit" ]; then
    say "TIMING_REPAIR: v++ link failed on timing ($hit) -- repairing"
    exit 0
  fi
  say "TIMING_REPAIR: v++ link failed, not on timing (no timing failure in ${vlog#"$PWD"/}) -- no repair"
  exit 3
fi
OUT="$TMP/timing_repair"; THREADS="${TIMING_REPAIR_THREADS:-32}"; STEPS_FILE=""; RUN=""; DCP=""
while [ $# -gt 0 ]; do
  case "$1" in
    --out) OUT=$(readlink -m "$2"); shift 2 ;;
    --threads) THREADS="$2"; shift 2 ;;
    --steps-file) STEPS_FILE=$(readlink -f "$2"); shift 2 ;;
    --run) RUN="$2"; shift 2 ;;
    --dcp) DCP=$(readlink -f "$2"); shift 2 ;;
    *) usage ;;
  esac
done
VIVADO="${VIVADO:-vivado}"
command -v "$VIVADO" >/dev/null || { echo "timing_repair: $VIVADO not found (source the Vivado settings)"; exit 2; }
RUNS="$TMP/link/vivado/vpl/prj/prj.runs"

# WNS WHS of a timing summary report ("Design Timing Summary" row)
rpt_slacks() { awk '/^ *WNS\(ns\) +TNS\(ns\)/ {getline; getline; print $1, $5; exit}' "$1"; }
newest() { ls -t "$@" 2>/dev/null | head -1; }

best_run=""; best_wns=""; best_whs=""; best_dcp=""
if [ -z "$DCP" ]; then
  [ -d "$RUNS" ] || { echo "timing_repair: no implementation runs in $RUNS"; exit 2; }
  echo "timing_repair: implementation runs in $RUNS"
  for d in "$RUNS"/impl_*/; do
    r=$(basename "$d")
    [ -z "$RUN" ] || [ "$r" = "$RUN" ] || continue
    dcp=$(newest "$d"dr_routed_timing.dcp "$d"*_postroute_physopt.dcp "$d"*_routed.dcp)
    rpt=$(newest "$d"*timing_summary*.rpt)
    if [ -z "$dcp" ] || [ -z "$rpt" ]; then echo "  $r: no routed checkpoint / timing report -- skipped"; continue; fi
    wns=; whs=; read -r wns whs < <(rpt_slacks "$rpt") || true
    if [ -z "${wns:-}" ] || [ -z "${whs:-}" ]; then echo "  $r: no timing summary in $(basename "$rpt") -- skipped"; continue; fi
    echo "  $r: WNS $wns WHS $whs  ($(basename "$rpt"), $(basename "$dcp"))"
    # better = WHS >= 0 beats WHS < 0, then the higher WNS
    if [ -z "$best_run" ] || awk -v w="$wns" -v h="$whs" -v bw="$best_wns" -v bh="$best_whs" \
         'BEGIN { a = (h >= 0); b = (bh >= 0); exit !((a > b) || (a == b && w > bw)) }'; then
      best_run=$r; best_wns=$wns; best_whs=$whs; best_dcp=$dcp
    fi
  done
  [ -n "$best_run" ] || { echo "timing_repair: no routed implementation run found${RUN:+ named $RUN}"; exit 2; }
  echo "timing_repair: best run $best_run (WNS $best_wns WHS $best_whs): $best_dcp"
else
  [ -f "$DCP" ] || { echo "timing_repair: no checkpoint $DCP"; exit 2; }
  best_run="${RUN:-external}"; best_dcp=$DCP
fi

mkdir -p "$OUT"
rm -f "$OUT/result.txt" "$OUT/best.dcp"
if [ -n "$STEPS_FILE" ]; then cp "$STEPS_FILE" "$OUT/steps.tcl"
else printf '%s\n' "${TIMING_REPAIR_STEPS:-$DEFAULT_STEPS}" | tr ';' '\n' | sed 's/^ *//' > "$OUT/steps.tcl"; fi
echo "timing_repair: steps ($OUT/steps.tcl):"; sed 's/^/    /' "$OUT/steps.tcl"

set +e
( cd "$OUT" && "$VIVADO" -mode batch -nojournal -notrace -log repair.log \
    -source "$TCL" -tclargs "$best_dcp" "$OUT" "$THREADS" "$OUT/steps.tcl" ) > "$OUT/vivado.stdout" 2>&1
rc=$?
set -e
grep '^TIMING_REPAIR' "$OUT/repair.log" | sed 's/^/  /' || true
[ -f "$OUT/result.txt" ] || { echo "timing_repair: Vivado failed (rc $rc), see $OUT/repair.log"; exit 2; }
{ echo "run=$best_run"; echo "run_report_wns=$best_wns"; echo "run_report_whs=$best_whs"; } >> "$OUT/result.txt"
. <(grep -E '^(status|wns_before|wns_after|whs_after)=' "$OUT/result.txt")
say "TIMING_REPAIR: run $best_run ($(basename "$best_dcp")) WNS $wns_before -> $wns_after, WHS $whs_after: $status -> $OUT/best.dcp"
[ "$rc" = 0 ] && [ "$status" = closed ]
