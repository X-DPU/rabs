#!/bin/bash
# job.sh -- run a job in this build's container; at most ONE at a time
# (one build per workspace: a second Vivado/PetaLinux run in the same tree
# corrupts both).
#   job.sh <log> <cmd...>    detached job, all output to <log>   (build.sh start)
#   job.sh --fg <cmd...>     same lock, output to the terminal  (build.sh run)
L=/opt/buildenv/logs
umask "${HOST_UMASK:-002}" 2>/dev/null || umask 002
exec 9>>"$L/.lock"

if [ "${1:-}" = --fg ]; then
    # foreground: stays in the terminal's process group (interactive tools
    # work, Ctrl-C reaches the job), recorded like a detached job so that
    # `build.sh info/ls/stop` see it
    shift
    flock -n 9 || { echo "build busy, a job is running: $(cat "$L/.current" 2>/dev/null)" >&2; exit 75; }
    source /opt/buildenv/env.sh
    echo "$*  [foreground]" > "$L/.current"
    echo "$$" > "$L/.pid"
    ps -o pgid= -p $$ | tr -d ' ' > "$L/.pgid"
    trap 'true' INT TERM            # survive Ctrl-C long enough to clean up; the job gets it
    "$@"; rc=$?
    rm -f "$L/.pid" "$L/.pgid" "$L/.current"
    exit "$rc"
fi

log=$1; shift
if ! flock -n 9; then
    echo "### refused: a job is already running: $(cat "$L/.current" 2>/dev/null)" > "$log"
    exit 75
fi
source /opt/buildenv/env.sh
{
    echo "### job:   $*"
    echo "### start: $(date -Is)  user=$(id -un)  cwd=$PWD  vivado=${XILINX_VIVADO:-none}"
} > "$log"
ln -sfn "$(basename "$log")" "$L/last.log"
echo "$*  [$(basename "$log")]" > "$L/.current"
rm -f "$L/.last_exit"

# own session + process group, so `build.sh stop` can end the whole job tree
setsid "$@" >> "$log" 2>&1 < /dev/null &
pid=$!
echo "$pid" > "$L/.pid"
echo "$pid" > "$L/.pgid"
wait "$pid"; rc=$?
echo "### end:   $(date -Is)  exit=$rc" >> "$log"
echo "$rc $(basename "$log")" > "$L/.last_exit"
rm -f "$L/.pid" "$L/.pgid" "$L/.current"
exit "$rc"
