#!/bin/bash
# rabs_exec.sh -- where a rabs build runs, and with which toolchain.
#
# The settings live in a local file next to the app Makefile (default
# .rabs.conf, never committed). Without it rabs builds on the host exactly as
# before; `make rabs-config` writes it, first from the environment found then.
# misc/exec.mk calls this script to run a build elsewhere.
#
#   rabs_exec.sh init   <conf>                       write <conf> from the current environment
#   rabs_exec.sh config <conf> [KEY=VALUE...]        (init if missing,) change keys, then show
#   rabs_exec.sh show   <conf>                       settings (+ the docker build, if used)
#   rabs_exec.sh host   <conf> [KEY=VALUE...] -- <cmd...>
#                       run <cmd> with the configured tools and license sourced
#   rabs_exec.sh docker <conf> [KEY=VALUE...] -- <cmd...>
#                       run <cmd> in this workspace's build container (created or
#                       recreated to match <conf> when needed)
#   rabs_exec.sh shell|stop <conf>                   shell in / stop the job of the container
#
# KEY=VALUE arguments override <conf> for this call only (config: written).
set -euo pipefail
RABS_MK_DOCKER=$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)/docker/build.sh   # rabs' own build container setup

KEYS=(RABS_EXEC RABS_XILINX_ROOT RABS_XILINX_VERSION RABS_PETALINUX_ROOT RABS_LICENSE
      RABS_DOCKER RABS_DOCKER_BUILD RABS_DOCKER_WORKSPACE RABS_DOCKER_MOUNTS
      RABS_DOCKER_OPTS)

die()  { echo "rabs: $*" >&2; exit 1; }
note() { echo "rabs: $*" >&2; }

is_key() { local k; for k in "${KEYS[@]}"; do [ "$k" = "$1" ] && return 0; done; return 1; }

load() {   # load <conf>: every key from the file (missing keys = empty)
    local k
    for k in "${KEYS[@]}"; do printf -v "$k" '%s' ""; done
    [ -f "$1" ] || die "no $1 -- run 'make rabs-config' in the app directory"
    while IFS= read -r line; do
        case "$line" in ''|'#'*) continue ;; esac
        k=${line%%=*}
        is_key "$k" && printf -v "$k" '%s' "${line#*=}"
    done < "$1"
    return 0
}

apply() {  # apply KEY=VALUE...: sets the keys; prints the number of arguments used
    local n=0 a
    for a in "$@"; do
        [ "$a" = -- ] && break
        case "$a" in *=*) ;; *) die "expected KEY=VALUE, got '$a'" ;; esac
        is_key "${a%%=*}" || die "unknown setting '${a%%=*}' (known: ${KEYS[*]})"
        printf -v "${a%%=*}" '%s' "${a#*=}"
        n=$((n+1))
    done
    echo "$n"
}

write() {   # write <conf>: all keys, with their explanations
    cat > "$1" <<EOF
# rabs build settings for this tree -- a local file, never committed.
# Written by 'make rabs-config' from the environment it found then; without this
# file rabs builds on the host exactly as it always did.
# Change it with:  make rabs-config KEY=VALUE ...   (or edit this file)
# Override for one run on the command line, e.g.  make all RABS_EXEC=host
#
# Where the build runs:
#   host   = in the calling shell, with its environment (the original rabs behaviour;
#            the toolchain below is only sourced when no Vitis is set up there)
#   docker = in this workspace's build container (RABS_DOCKER), the whole make
#            invocation is re-run inside it, as you (identity passthrough: same
#            user, uid, gid, groups and umask -- the files it writes are yours)
RABS_EXEC=$RABS_EXEC

# Toolchain: <root>/Vitis/<version> or <root>/<version>/Vitis, PetaLinux <root>/<version>
RABS_XILINX_ROOT=$RABS_XILINX_ROOT
RABS_XILINX_VERSION=$RABS_XILINX_VERSION
RABS_PETALINUX_ROOT=$RABS_PETALINUX_ROOT

# License servers (XILINXD_LICENSE_FILE for every build step)
RABS_LICENSE=$RABS_LICENSE

# --- docker only ---------------------------------------------------------------
# the build-container manager (empty = rabs' own mk/docker/build.sh)
RABS_DOCKER=$RABS_DOCKER
# name of this tree's build container, and the directory mounted into it
RABS_DOCKER_BUILD=$RABS_DOCKER_BUILD
RABS_DOCKER_WORKSPACE=$RABS_DOCKER_WORKSPACE
# extra paths mounted at the same path, space separated, :ro = read-only
RABS_DOCKER_MOUNTS=$RABS_DOCKER_MOUNTS
# more options for 'build.sh new', e.g. -c 32 -M 128g
RABS_DOCKER_OPTS=$RABS_DOCKER_OPTS
EOF
}

check() {   # validate the loaded settings
    case "$RABS_EXEC" in host|docker) ;; *) die "RABS_EXEC='$RABS_EXEC': use host or docker" ;; esac
    return 0
}

settings_file() {   # the Vitis (else Vivado) settings script of the configured toolchain
    local r=$RABS_XILINX_ROOT v=$RABS_XILINX_VERSION f
    for f in "$r/Vitis/$v/settings64.sh" "$r/$v/Vitis/settings64.sh" \
             "$r/Vivado/$v/settings64.sh" "$r/$v/Vivado/settings64.sh"; do
        [ -f "$f" ] && { echo "$f"; return 0; }
    done
    return 1
}

src() { local f=$1; shift; source "$f" >/dev/null 2>&1; }   # no arguments leak into $f

need_docker() {
    [ -n "$RABS_DOCKER" ] || RABS_DOCKER=$RABS_MK_DOCKER                 # empty = rabs' own (mk/docker/build.sh)
    [ -x "$RABS_DOCKER" ] || die "RABS_DOCKER=$RABS_DOCKER is not an executable"
    [ -n "$RABS_DOCKER_BUILD" ] || die "RABS_DOCKER_BUILD is not set"
    return 0
}

check_mounts() {   # every extra mount must exist
    local m
    for m in $RABS_DOCKER_MOUNTS; do
        [ -e "${m%:ro}" ] || die "RABS_DOCKER_MOUNTS: no such path ${m%:ro}"
    done
    return 0
}

norm_mounts() {   # the mount list as build.sh records it: real paths, :ro kept
    local m out=()
    for m in $RABS_DOCKER_MOUNTS; do
        out+=("$(realpath -e "${m%:ro}")${m#"${m%:ro}"}")
    done
    echo "${out[*]}"
}

ensure_build() {   # create this tree's container, or recreate it if it no longer matches
    local info="" mism="" want_m groups="" g gn
    need_docker
    [ -n "$RABS_XILINX_ROOT" ] && [ -n "$RABS_XILINX_VERSION" ] || \
        die "docker builds need RABS_XILINX_ROOT and RABS_XILINX_VERSION (make rabs-config ...)"
    [ -d "$RABS_DOCKER_WORKSPACE" ] || die "RABS_DOCKER_WORKSPACE=$RABS_DOCKER_WORKSPACE: no such directory"
    case "$(realpath "$PWD")/" in "$(realpath "$RABS_DOCKER_WORKSPACE")"/*) ;;
        *) die "the app directory $PWD is outside RABS_DOCKER_WORKSPACE=$RABS_DOCKER_WORKSPACE" ;; esac
    check_mounts
    for g in $(id -G); do gn=$(getent group "$g" | cut -d: -f1); groups+="$g:${gn:-g$g} "; done
    want_m=$(norm_mounts)
    info=$("$RABS_DOCKER" info "$RABS_DOCKER_BUILD" 2>/dev/null) || info=""
    if [ -n "$info" ]; then
        get() { sed -n "s/^$1=//p" <<<"$info"; }
        [ "$(get workspace)" = "$(realpath "$RABS_DOCKER_WORKSPACE")" ] || mism+=" workspace"
        [ "$(get xilinx)"    = "$(realpath "$RABS_XILINX_ROOT")" ]      || mism+=" toolchain-root"
        [ "$(get version)"   = "$RABS_XILINX_VERSION" ]                 || mism+=" version"
        [ "$(get uid):$(get gid):$(get user)" = "$(id -u):$(id -g):$(id -un)" ] || mism+=" user"
        [ "$(get groups)"    = "${groups% }" ]                          || mism+=" groups"
        [ "$(get mounts)"    = "$want_m" ]                              || mism+=" mounts"
        [ "$(get image_current)" != no ]                                || mism+=" base-image(updated)"
        if [ -n "$mism" ]; then
            [ "$(get job)" = running ] && \
                die "build container '$RABS_DOCKER_BUILD' differs from the settings in:$mism, but a job is running in it"
            note "build container '$RABS_DOCKER_BUILD' differs from the settings in:$mism -- recreating it"
            "$RABS_DOCKER" rm "$RABS_DOCKER_BUILD" >/dev/null
            info=""
        fi
    fi
    if [ -z "$info" ]; then
        local args=(new "$RABS_DOCKER_BUILD" -w "$RABS_DOCKER_WORKSPACE" -x "$RABS_XILINX_ROOT" -v "$RABS_XILINX_VERSION")
        local m extra=()
        for m in $RABS_DOCKER_MOUNTS; do args+=(-m "$m"); done
        read -ra extra <<<"$RABS_DOCKER_OPTS"
        args+=("${extra[@]}")
        note "creating build container '$RABS_DOCKER_BUILD' (Xilinx $RABS_XILINX_VERSION, $RABS_DOCKER_WORKSPACE)"
        BUILD_LICENSE="$RABS_LICENSE" PETALINUX_ROOT="$RABS_PETALINUX_ROOT" "$RABS_DOCKER" "${args[@]}" >&2
    fi
}

show() {
    local k
    echo "rabs build settings ($conf):"
    for k in "${KEYS[@]}"; do
        case "$k" in RABS_DOCKER*) [ "$RABS_EXEC" = docker ] || continue ;; esac
        printf "  %-22s %s\n" "$k" "${!k}"
    done
    if [ "$RABS_EXEC" = host ]; then
        local f; f=$(settings_file || true)
        echo "  toolchain settings     ${f:-(none found for these values)}"
        echo "  (host: used only when the calling shell has no Vitis set up; XILINX_VITIS=${XILINX_VITIS:-unset})"
    elif RABS_DOCKER=${RABS_DOCKER:-$RABS_MK_DOCKER}; [ -x "$RABS_DOCKER" ]; then
        echo "build container ($RABS_DOCKER):"
        "$RABS_DOCKER" info "$RABS_DOCKER_BUILD" 2>/dev/null | sed 's/^/  /' || echo "  not created yet (the next build creates it)"
    fi
}

cmd=${1:-}; conf=${2:-}
[ -n "$cmd" ] && [ -n "$conf" ] || { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
shift 2

init_conf() {
    # values of the environment rabs runs in now: host mode then changes nothing
    for k in "${KEYS[@]}"; do printf -v "$k" '%s' ""; done
    RABS_EXEC=host
    t=${XILINX_VITIS:-${XILINX_VIVADO:-}}
    if [ -n "$t" ]; then
        b=$(basename "$t"); p=$(dirname "$t")
        if [[ $b =~ ^20[0-9][0-9]\.[0-9]+$ ]]; then              # <root>/Vitis/<ver>
            RABS_XILINX_VERSION=$b; RABS_XILINX_ROOT=$(dirname "$p")
        elif [[ $(basename "$p") =~ ^20[0-9][0-9]\.[0-9]+$ ]]; then # <root>/<ver>/Vitis
            RABS_XILINX_VERSION=$(basename "$p"); RABS_XILINX_ROOT=$(dirname "$p")
        fi
    fi
    [ -n "${PETALINUX:-}" ] && RABS_PETALINUX_ROOT=$(dirname "$PETALINUX")
    RABS_LICENSE=${XILINXD_LICENSE_FILE:-${LM_LICENSE_FILE:-}}
    RABS_DOCKER=${RABS_DOCKER_DEFAULT:-$RABS_MK_DOCKER}                # rabs' own build container (mk/docker)
    RABS_DOCKER_WORKSPACE=$(realpath ..)                       # the tree above the app
    base=$(basename "$RABS_DOCKER_WORKSPACE" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9_.\n-' '-' | cut -c1-28)
    RABS_DOCKER_BUILD="rabs-${base#-}-$(printf '%s' "$RABS_DOCKER_WORKSPACE" | md5sum | cut -c1-6)"
    [ -d /opt/xilinx ] && RABS_DOCKER_MOUNTS="/opt/xilinx:ro"
    write "$conf"
    # keep the local file out of 'git status' without touching the app's .gitignore
    if ex=$(git rev-parse --git-path info/exclude 2>/dev/null); then
        mkdir -p "$(dirname "$ex")"
        grep -qxF "/$conf" "$ex" 2>/dev/null || echo "/$conf" >> "$ex"
    fi
    note "wrote $conf (RABS_EXEC=host, Xilinx ${RABS_XILINX_VERSION:-?} from ${RABS_XILINX_ROOT:-?})"
}

case "$cmd" in
init)
    init_conf ;;

config)
    [ -f "$conf" ] || init_conf
    load "$conf"
    apply "$@" >/dev/null
    check
    write "$conf"
    [ "$RABS_EXEC" = docker ] && need_docker
    show ;;

show)
    load "$conf"; check; show ;;

host)
    load "$conf"; n=$(apply "$@"); shift "$n"; [ "${1:-}" = -- ] && shift
    check
    [ $# -gt 0 ] || die "host: no command"
    f=$(settings_file) || die "no Vitis/Vivado $RABS_XILINX_VERSION under $RABS_XILINX_ROOT"
    src "$f"
    if [ -n "$RABS_PETALINUX_ROOT" ] && [ -f "$RABS_PETALINUX_ROOT/$RABS_XILINX_VERSION/settings.sh" ]; then
        src "$RABS_PETALINUX_ROOT/$RABS_XILINX_VERSION/settings.sh"
    fi
    if [ -z "${XILINX_XRT:-}" ] && [ -f /opt/xilinx/xrt/setup.sh ]; then src /opt/xilinx/xrt/setup.sh; fi
    [ -n "$RABS_LICENSE" ] && export XILINXD_LICENSE_FILE=$RABS_LICENSE
    export RABS_IN_ENV=1
    note "host build with $f"
    exec env -u MAKEFLAGS -u MFLAGS -u MAKELEVEL "$@" ;;

docker)
    load "$conf"; n=$(apply "$@"); shift "$n"; [ "${1:-}" = -- ] && shift
    check
    [ $# -gt 0 ] || die "docker: no command"
    ensure_build
    exec "$RABS_DOCKER" run "$RABS_DOCKER_BUILD" \
        env ${RABS_LICENSE:+XILINXD_LICENSE_FILE="$RABS_LICENSE"} "$@" ;;

shell)
    load "$conf"; check; ensure_build
    exec "$RABS_DOCKER" shell "$RABS_DOCKER_BUILD" ;;

stop)
    load "$conf"; need_docker
    exec "$RABS_DOCKER" stop "$RABS_DOCKER_BUILD" ;;

*) die "unknown command '$cmd'" ;;
esac
