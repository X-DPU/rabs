#!/bin/bash
# The build container's own environment. Source it (the entrypoint already
# does for every command):   source /opt/buildenv/env.sh
# It depends only on what the container was started with, never on the host
# user's ~/.bashrc, ~/.Xilinx or ~/.flexlmrc.
#   XILINX_ROOT       where the Xilinx tools are mounted   (default /tools/Xilinx)
#   XILINX_VERSION    tool release                         (default 2022.1)
#   PETALINUX_ROOT    PetaLinux install root               (default $XILINX_ROOT/petalinux)
#   XRT_ROOT          XRT install, sourced if present      (default /opt/xilinx/xrt)
#   BUILD_LICENSE     XILINXD_LICENSE_FILE for the build
#                     (default 2100@127.0.0.1:2101@127.0.0.1)
export XILINX_ROOT=${XILINX_ROOT:-/tools/Xilinx}
export XILINX_VERSION=${XILINX_VERSION:-2022.1}
export PETALINUX_ROOT=${PETALINUX_ROOT:-$XILINX_ROOT/petalinux}
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

# (shift first: a sourced script sees the function's arguments as its own, and
#  PetaLinux' settings.sh treats $1 as the install directory)
_be_src() { local f=$1; shift; [ -f "$f" ] && { source "$f" >/dev/null; return 0; }; return 1; }

# Vitis' settings pull in Vivado and Vitis HLS too; fall back to Vivado alone.
if [ -z "${XILINX_VIVADO:-}" ]; then
    _be_src "$XILINX_ROOT/Vitis/$XILINX_VERSION/settings64.sh" \
 || _be_src "$XILINX_ROOT/$XILINX_VERSION/Vitis/settings64.sh" \
 || _be_src "$XILINX_ROOT/Vivado/$XILINX_VERSION/settings64.sh" \
 || _be_src "$XILINX_ROOT/$XILINX_VERSION/Vivado/settings64.sh" \
 || echo "[buildenv] WARNING: no Vitis/Vivado $XILINX_VERSION under $XILINX_ROOT" >&2
fi
# PetaLinux exists up to 2024.x; from 2025.1 on the Yocto-based EDF flow replaces
# it (layers fetched with repo, built with bitbake -- nothing to source here),
# so a missing PetaLinux is only worth a note for the releases that had one.
if [ -z "${PETALINUX:-}" ]; then
    if ! _be_src "$PETALINUX_ROOT/$XILINX_VERSION/settings.sh"; then
        case "$XILINX_VERSION" in
            20[01][0-9].*|202[0-4].*) echo "[buildenv] note: no PetaLinux $XILINX_VERSION under $PETALINUX_ROOT" >&2 ;;
        esac
    fi
fi
unset -f _be_src

# XRT (host-side runtime, includes and xclbinutil), if it is mounted.
export XRT_ROOT=${XRT_ROOT:-/opt/xilinx/xrt}
if [ -z "${XILINX_XRT:-}" ] && [ -f "$XRT_ROOT/setup.sh" ]; then
    source "$XRT_ROOT/setup.sh" >/dev/null 2>&1 || true
fi

# Wrappers that let the PetaLinux tools run as root (see bin/plnx-wrap); they
# must come before the real tools in PATH.
case ":$PATH:" in *:/opt/buildenv/bin:*) ;; *) export PATH=/opt/buildenv/bin:$PATH ;; esac

# License servers (default: the ones published on this host's loopback).
export XILINXD_LICENSE_FILE=${BUILD_LICENSE:-2100@127.0.0.1:2101@127.0.0.1}
unset LM_LICENSE_FILE

# Identity passthrough: the umask of the host shell that started this command
# (build.sh passes it), so new files get the permissions a host build gives them.
case "${HOST_UMASK:-}" in [0-7][0-7][0-7]|[0-7][0-7][0-7][0-7]) umask "$HOST_UMASK" ;; esac

# aiecompiler / bitbake open many files
ulimit -n "$(ulimit -Hn)" 2>/dev/null || true
