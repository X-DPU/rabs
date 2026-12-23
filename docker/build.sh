#!/bin/bash
# build.sh -- Vivado / Vitis / PetaLinux / EDF builds in containers:
# one base image per OS, one named container per build workspace, any number
# of builds side by side. Each container is its own isolated system (own
# HOME, /tmp, user, environment); the image is shared copy-on-write, not copied.
#
#   build.sh init  [-o 20.04|22.04]        build the base image (both OSes without -o; `new` builds
#                                          a missing one by itself)
#   build.sh new   <name> -w <codebase> [-x <xilinx root>] [-v <version>] [-o <os>]
#                  [-m <path>[:ro]]... [-r] [-c <cpus>] [-M <memory>] [-f]
#                                          create the container for one build
#   build.sh start <name> <cmd...>         run a job detached, log in logs/<name>/
#   build.sh run   <name> <cmd...>         run a command in the foreground
#   build.sh shell <name>                  interactive shell (works during a job)
#   build.sh logs  <name> [-f]             the last job's log (-f: follow)
#   build.sh ls                            all builds: state, version, workspace, job
#   build.sh info  <name>                  one build as KEY=value lines (for scripts)
#   build.sh stop  <name> [-9]             end the running job (container stays)
#   build.sh rm    <name> [-f]             remove the container (-f: even with a job)
#   build.sh test  [-x ..] [-v ..] [-r]    smoke test in a throwaway container
#
# new: -w codebase, mounted read-write, same path (required)
#      -x Xilinx tools root, mounted read-only     (default /tools/Xilinx)
#      -v tool release                             (default 2022.1)
#      -o 20.04 | 22.04          (default: 20.04 up to 2023.x, else 22.04)
#      -m extra path, same path, repeatable, :ro for read-only
#      -r build as root          (default: identity passthrough, see below)
#      -c / -M  CPU / memory limit for this build (docker --cpus / --memory)
#      -f allow a second build on a workspace that already has one
#
# Identity passthrough (default): inside the container you are the host user --
# same name, uid, gid and supplementary groups, and each command runs with the
# umask of the shell that started it -- so everything a build writes into the
# workspace is owned and permissioned exactly as a host build would leave it,
# and can be used, checked and deleted outside the container as usual.
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMG=vivado-build
# job logs and job state, per host (containers are per host); outside the source tree.
# BUILD_LOGS overrides. (The standalone hacc_env copy kept them in $DIR/logs.)
LOGS=${BUILD_LOGS:-${XDG_STATE_HOME:-$HOME/.local/state}/rabs-docker/$(hostname -s)}
B=/opt/buildenv

die()   { echo "build.sh: $*" >&2; exit 1; }
usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; }
cname() { echo "vb-$1"; }
check_name() { [[ ${1:-} =~ ^[a-z0-9][a-z0-9_.-]{0,40}$ ]] || die "bad build name '${1:-}' (lowercase letters, digits, _ . -)"; }
exists()  { docker inspect "$(cname "$1")" >/dev/null 2>&1; }
label()   { docker inspect -f "{{index .Config.Labels \"vivado.$2\"}}" "$(cname "$1")"; }
running() { [ "$(docker inspect -f '{{.State.Running}}' "$(cname "$1")" 2>/dev/null)" = true ]; }
os_for()  { case "${1%%.*}" in 201*|2020|2021|2022|2023) echo 20.04 ;; *) echo 22.04 ;; esac; }

wait_ready() {
    local i
    for i in $(seq 1 50); do
        docker exec "$(cname "$1")" test -e /run/buildenv.ready 2>/dev/null && return 0
        running "$1" || break
        sleep 0.2
    done
    docker logs --tail 20 "$(cname "$1")" >&2
    die "container of build '$1' did not come up"
}

need() {   # the build exists; start its container if it was stopped (e.g. reboot)
    check_name "${1:-}"
    exists "$1" || die "no build named '$1' (see: build.sh ls)"
    running "$1" || { docker start "$(cname "$1")" >/dev/null; wait_ready "$1"; }
}

job_pid() {   # pid of the running job, empty if none
    local f=$LOGS/$1/.pid p
    [ -f "$f" ] || return 0
    p=$(cat "$f")
    running "$1" && docker exec "$(cname "$1")" kill -0 "$p" 2>/dev/null && echo "$p"
    return 0
}

dexec() {  # dexec <name> [docker exec flags...] -- <cmd...>: as the build's user, in its workspace
    local n=$1; shift
    local flags=()
    while [ "$1" != -- ]; do flags+=("$1"); shift; done; shift
    local c uid ws pw wd
    c=$(cname "$n"); uid=$(label "$n" uid); ws=$(label "$n" workspace)
    pw=$(docker exec "$c" getent passwd "$uid")
    wd=$ws
    case "$PWD/" in "$ws"/*) wd=$PWD ;; esac          # inside the workspace: stay where you are
    # by name: docker then also applies the user's supplementary groups
    docker exec "${flags[@]}" -u "$(echo "$pw" | cut -d: -f1)" \
        -e HOME="$(echo "$pw" | cut -d: -f6)" -e USER="$(echo "$pw" | cut -d: -f1)" \
        -e HOST_UMASK="$(umask)" -w "$wd" "$c" "$@"
}

# ---- options of init / new / test --------------------------------------------
XR=/tools/Xilinx; WS=""; VER=2022.1; OS=""; EXTRA=(); MOUNTS=(); AS_ROOT=0; LIMITS=(); FORCE=0; REST=0
parse() {
    local OPTIND=1 o mp
    while getopts "x:w:v:o:m:rc:M:f" o; do case $o in
        x) XR=$(realpath "$OPTARG") ;;
        w) WS=$(realpath "$OPTARG") ;;
        v) VER=$OPTARG ;;
        o) OS=$OPTARG ;;
        m) mp=$(realpath -e "${OPTARG%:ro}") || die "no such path: ${OPTARG%:ro}"
           MOUNTS+=("$mp${OPTARG#"${OPTARG%:ro}"}")
           if [ "$OPTARG" = "${OPTARG%:ro}" ]; then EXTRA+=(-v "$mp:$mp"); else EXTRA+=(-v "$mp:$mp:ro"); fi ;;
        r) AS_ROOT=1 ;;
        c) LIMITS+=(--cpus "$OPTARG") ;;
        M) LIMITS+=(--memory "$OPTARG") ;;
        f) FORCE=1 ;;
        *) usage; exit 1 ;;
    esac; done
    REST=$((OPTIND-1))
}

create() {   # create <name>: uses the parsed options
    local n=$1 c uid gid user groups="" other g gn
    c=$(cname "$n")
    [ -n "$WS" ] || die "new: -w <codebase> is required"
    [ -d "$WS" ] || die "no such directory: $WS"
    [ -d "$XR" ] || die "no such directory: $XR"
    [ -n "$OS" ] || OS=$(os_for "$VER")
    if ! docker image inspect "$IMG:ubuntu$OS" >/dev/null 2>&1; then   # first use on this host: build the base image
        echo "build.sh: no base image $IMG:ubuntu$OS on this host -- building it from $DIR/Dockerfile (once, ~10 min)" >&2
        docker build --build-arg UBUNTU="$OS" -t "$IMG:ubuntu$OS" "$DIR" >&2 || die "building $IMG:ubuntu$OS failed"
    fi
    other=$(docker ps -a --filter label=vivado.build=1 --filter "label=vivado.workspace=$WS" \
            --format '{{.Label "vivado.name"}}' | tr '\n' ' ')
    [ -z "$other" ] || [ "$FORCE" = 1 ] || \
        die "workspace $WS already belongs to build: $other(one build per workspace; -f to override)"
    if [ "$AS_ROOT" = 1 ]; then
        uid=0 gid=0 user=root
    else
        uid=$(id -u) gid=$(id -g) user=$(id -un)
        for g in $(id -G); do
            gn=$(getent group "$g" | cut -d: -f1); groups+="$g:${gn:-g$g} "
        done
        groups=${groups% }
    fi
    mkdir -p "$LOGS/$n"; chmod 2775 "$LOGS/$n"
    docker run -d --name "$c" \
        --label vivado.build=1 --label "vivado.name=$n" --label "vivado.workspace=$WS" \
        --label "vivado.xilinx=$XR" --label "vivado.version=$VER" --label "vivado.os=$OS" \
        --label "vivado.uid=$uid" --label "vivado.gid=$gid" --label "vivado.mounts=${MOUNTS[*]}" \
        --label "vivado.user=$user" --label "vivado.groups=$groups" \
        --network host --init --security-opt seccomp=unconfined \
        --ulimit nofile=1048576:1048576 "${LIMITS[@]}" \
        -e BUILD_NAME="$n" -e HOST_UID="$uid" -e HOST_GID="$gid" \
        -e HOST_USER="$user" -e HOST_GROUPS="$groups" \
        -e XILINX_ROOT="$XR" -e XILINX_VERSION="$VER" \
        -e BUILD_LICENSE="${BUILD_LICENSE:-2100@127.0.0.1:2101@127.0.0.1}" \
        ${PETALINUX_ROOT:+-e PETALINUX_ROOT="$PETALINUX_ROOT"} \
        -v "$XR:$XR:ro" -v "$WS:$WS" -v "$LOGS/$n:$B/logs" "${EXTRA[@]}" \
        -w "$WS" "$IMG:ubuntu$OS" sleep infinity >/dev/null
    wait_ready "$n"
}

cmd=${1:-help}; shift || true
case "$cmd" in
init|image)
    parse "$@"; shift "$REST"
    for o in ${OS:-20.04 22.04}; do
        echo "== $IMG:ubuntu$o"
        docker build --build-arg UBUNTU="$o" -t "$IMG:ubuntu$o" "$DIR"
    done ;;

new)
    n=${1:-}; check_name "$n"; shift
    exists "$n" && die "build '$n' already exists (build.sh rm $n to recreate)"
    parse "$@"; shift "$REST"
    [ $# -eq 0 ] || die "new: unexpected arguments: $*"
    create "$n"
    echo "build '$n' ready: container $(cname "$n"), Ubuntu $OS, Xilinx $VER from $XR"
    echo "  workspace $WS   user $(label "$n" user) ($(label "$n" uid):$(label "$n" gid))   logs $LOGS/$n"
    echo "  next: build.sh start $n <command>   |   build.sh shell $n" ;;

start)
    n=${1:-}; need "$n"; shift
    [ $# -gt 0 ] || die "start: no command given"
    [ -z "$(job_pid "$n")" ] || die "build '$n' is busy: $(cat "$LOGS/$n/.current" 2>/dev/null) (build.sh logs $n -f)"
    ts=$(date +%Y%m%d-%H%M%S)
    dexec "$n" -d -- "$B/job.sh" "$B/logs/$ts.log" "$@"
    log=$LOGS/$n/$ts.log
    for i in $(seq 1 50); do [ -s "$log" ] && break; sleep 0.2; done
    grep -q "^### refused" "$log" 2>/dev/null && die "$(cat "$log")"
    echo "build '$n': started  $*"
    echo "  log: $log   (build.sh logs $n -f)" ;;

run)
    n=${1:-}; need "$n"; shift
    [ $# -gt 0 ] || die "run: no command given"
    tty=(-i); [ -t 0 ] && [ -t 1 ] && tty=(-it)
    dexec "$n" "${tty[@]}" -- "$B/job.sh" --fg "$@" ;;

shell)
    n=${1:-}; need "$n"
    tty=(-i); [ -t 0 ] && [ -t 1 ] && tty=(-it)
    dexec "$n" "${tty[@]}" -- bash --rcfile "$B/shellrc" -i ;;

logs)
    n=${1:-}; check_name "$n"; f=$LOGS/$n/last.log
    [ -e "$f" ] || die "no job log for build '$n' yet"
    echo "== $(readlink -f "$f")"
    if [ "${2:-}" = -f ]; then tail -n 40 -F "$f"; else tail -n 40 "$f"; fi ;;

ls|ps)
    fmt="%-18s %-8s %-8s %-6s %-5s %s\n"
    printf "$fmt" BUILD STATE VERSION OS UID "WORKSPACE  |  JOB"
    for c in $(docker ps -a --filter label=vivado.build=1 --format '{{.Names}}' | sort); do
        n=${c#vb-}
        st=$(docker inspect -f '{{.State.Status}}' "$c")
        job=idle
        if [ -n "$(job_pid "$n")" ]; then
            job="RUNNING $(cat "$LOGS/$n/.current" 2>/dev/null)"
        elif [ -f "$LOGS/$n/.last_exit" ]; then
            read -r rc lg < "$LOGS/$n/.last_exit"; job="last job exit=$rc ($lg)"
        fi
        printf "$fmt" "$n" "$st" "$(label "$n" version)" "$(label "$n" os)" "$(label "$n" uid)" \
               "$(label "$n" workspace)  |  $job"
    done ;;

info)
    n=${1:-}; check_name "$n"; exists "$n" || exit 1
    p=$(job_pid "$n")
    echo "name=$n"
    echo "container=$(cname "$n")"
    echo "state=$(docker inspect -f '{{.State.Status}}' "$(cname "$n")")"
    for k in workspace xilinx version os user uid gid groups mounts; do echo "$k=$(label "$n" "$k")"; done
    echo "job=$([ -n "$p" ] && echo running || echo idle)"
    cur=$(docker image inspect -f '{{.Id}}' "$IMG:ubuntu$(label "$n" os)" 2>/dev/null || true)
    echo "image_current=$([ "$(docker inspect -f '{{.Image}}' "$(cname "$n")")" = "$cur" ] && echo yes || echo no)"
    echo "logs=$LOGS/$n" ;;

stop)
    n=${1:-}; need "$n"
    p=$(job_pid "$n"); [ -n "$p" ] || die "build '$n' has no running job"
    g=$(cat "$LOGS/$n/.pgid" 2>/dev/null || echo "$p")
    sig=TERM; [ "${2:-}" = -9 ] && sig=KILL
    docker exec -u 0 "$(cname "$n")" kill -"$sig" -- "-$g"
    echo "build '$n': sent $sig to job (process group $g)" ;;

rm)
    n=${1:-}; check_name "$n"; exists "$n" || die "no build named '$n'"
    if [ -n "$(job_pid "$n")" ] && [ "${2:-}" != -f ]; then
        die "build '$n' has a running job (build.sh stop $n, or rm $n -f)"
    fi
    docker rm -f "$(cname "$n")" >/dev/null
    echo "build '$n' removed (logs kept in $LOGS/$n)" ;;

test)
    parse "$@"; shift "$REST"
    n="smoke-$$"; [ -n "$WS" ] || { WS=$LOGS/.smoke-$$; mkdir -p "$WS"; }
    trap 'docker rm -f "$(cname "$n")" >/dev/null 2>&1; rm -rf "$LOGS/$n" "$LOGS/.smoke-$$"' EXIT
    FORCE=1 create "$n"
    dexec "$n" -i -- "$B/job.sh" --fg "$B/smoke.sh" ;;

help|-h|--help) usage ;;
*) echo "unknown command: $cmd" >&2; usage; exit 1 ;;
esac
