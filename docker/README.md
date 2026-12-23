<!-- part of rabs (app/mk/docker); taken over from hacc_env control/vivado 67516ca on 2026-12-23 -->
# Build containers (Vivado / Vitis / PetaLinux / EDF)

Self-contained: this folder (`Dockerfile`, `build.sh`, `env.sh`,
`entrypoint.sh`, `job.sh`, `shellrc`, `fakeuid.c`, `bin/`, `smoke.sh`) is the
whole setup and depends on nothing outside it.

**One base image, one container per build.** `build.sh init` builds the base
image once. `build.sh new <name> -w <codebase>` creates a long-lived container
for one build workspace, with a unique name (`vb-<name>`). Each container is
its own isolated system (HOME, /tmp, user, environment, running processes),
so any number of builds run side by side. The image is shared
copy-on-write; it is not copied per build.

The image holds only the OS libraries and host tools the Xilinx/AMD tools
need. The tools and the codebase are bind-mounted when the build is created,
at the same absolute paths as on the host, because Vivado projects and
bitbake caches record absolute paths. Mounts are fixed for a container's
lifetime: to change `-w`, `-x`, `-v` or `-m`, `rm` the build and `new` it again.

| base image | for | used when `-v` is |
|------------|-----|-------------------|
| `vivado-build:ubuntu20.04` | Vivado/Vitis/PetaLinux 2022.1 | 2023.x or older |
| `vivado-build:ubuntu22.04` | Vivado/Vitis 2025.x / 2026.x and the Yocto-based EDF flow | 2024.x or newer |

## Use
    ./build.sh init                                  # once: both base images
    ./build.sh new jev  -w /local_data/xtra/ws_jev            # 2022.1, your uid
    ./build.sh new ddr  -w /local_data/xtra/ws_ddr  -c 32     # another, max 32 CPUs
    ./build.sh new edf  -w /local_data/xtra/ws_edf  -v 2026.1 -r   # 22.04 image, root

    ./build.sh start jev make all app=jev_e2e        # detached job, logged
    ./build.sh start ddr make all app=platform_multi_noc_test
    ./build.sh ls                                    # every build and its job
    ./build.sh logs jev -f                           # follow the job's output
    ./build.sh shell jev                             # look around, even during a job
    ./build.sh run jev petalinux-config              # foreground / interactive
    ./build.sh stop jev                              # end the job, keep the build
    ./build.sh rm jev                                # remove the container

| `new` option | meaning | default |
|--------------|---------|---------|
| `-w` | codebase, mounted read-write, the working directory | required |
| `-x` | Xilinx tools root, mounted read-only | `/tools/Xilinx` |
| `-v` | tool release | `2022.1` |
| `-o` | base image OS, `20.04` or `22.04` | from `-v` |
| `-m` | extra path mounted at the same path, repeatable, `:ro` for read-only | none |
| `-r` | build as root inside the container (files it writes belong to root) | identity passthrough |
| `-c` / `-M` | CPU / memory limit for this build | none |
| `-f` | allow a second build on a workspace that already has one | refused |

## Rules the manager enforces
* **One build per workspace**: `new` refuses a workspace that already has a
  build (`-f` overrides).
* **One job per build**: `start` and `run` refuse while a job is running in
  that build (a second Vivado/PetaLinux run in one tree corrupts both).
  `shell` is always allowed, for looking around.
* Every `start` job gets a log `~/.local/state/rabs-docker/<host>/<name>/<timestamp>.log` with a header
  (command, user, tool path) and a footer (exit code); `.../<name>/last.log`
  points to the newest. `stop` ends the job's whole process tree.
* A stopped container (e.g. after a host reboot) is started again by the next
  command for that build; a job that was running is not resumed.

## File ownership: identity passthrough
Without `-r` you are yourself inside the container: the same user name, uid,
gid and supplementary groups as on the host (set up when the container is
created), and every `run` / `start` / `shell` takes the umask of the shell that
called it. Files a build writes into the workspace are owned and permissioned
exactly as a host build would leave them, so they can be used, checked and
removed outside the container, and group-only directories you can read on the
host are readable in the build too. `build.sh info` shows `user`, `uid`, `gid`
and `groups`.

## From rabs (the app make system)
rabs can run its builds here by itself; a tree without a `.rabs.conf` builds
on the host exactly as before. To opt a tree in:

    make rabs-config RABS_EXEC=docker RABS_DOCKER=/mnt/home/xtra/env/control/vivado/build.sh
    make all app=<name>          # re-run inside this tree's build container

rabs keeps the toolchain, version, license servers and docker settings in the
tree's local `.rabs.conf` and creates / recreates its container
(`rabs-<dir>-<hash>`) with `build.sh new` as needed; see "Where a build runs"
in the rabs README. `build.sh ls`, `logs`, `shell` and `stop` work on it like
on any other build. rabs always uses identity passthrough (never `-r`).

## The container's own environment
`/opt/buildenv/env.sh` (source: `env.sh`) is sourced for every job and
every shell. It sources the Vitis/Vivado settings and the PetaLinux settings
of `XILINX_VERSION` under `XILINX_ROOT` (both `<root>/Vitis/<ver>` and
`<root>/<ver>/Vitis` layouts; PetaLinux under `PETALINUX_ROOT`, default
`<root>/petalinux`), sets `XILINXD_LICENSE_FILE` from `BUILD_LICENSE` and a
UTF-8 locale. Nothing comes from the host user's `~/.bashrc`, `~/.Xilinx` or
`~/.flexlmrc`: HOME is inside the build's own container.

## EDF / Yocto builds (2025.1 and later)
From 2025.1 the Yocto-based Embedded Development Framework (EDF) replaces
PetaLinux. The 22.04 image has its host requirements, `repo` (current
launcher) and `sdtgen` comes with Vitis; there is nothing to source -- the
project's own script fetches the layers and runs bitbake (example: v80_mini
`edf/edf.sh`, tested with 2026.1: boot.bin + Linux disk image).

    ./build.sh new v80 -w /local_data/xtra/v80_mini -v 2026.1
    ./build.sh start v80 bash -c 'cd /local_data/xtra/v80_mini && make xsa-ps && make edf'

* **Run as yourself** (the default). bitbake refuses root; in a `-r` build use
  `nonroot bitbake ...`.
* **sstate mirror and caches must be visible in the container.** AMD's prebuilt
  cache under the Xilinx root (`/tools/Xilinx/sstate-cache-<ver>`) is, through
  the read-only `-x` mount; downloads and the local sstate live in the
  workspace unless you mount a shared cache: `-m /path/to/yocto-cache` and
  point the project at it (v80_mini: `EDF_DL_DIR`, `EDF_SSTATE_DIR`).
* **Disk**: a first Linux image build takes about 65 GB (build 24, downloads
  34, local sstate 7) even with 96 % of the tasks taken from the mirror.
* `repo` leaves a `gpg-agent` running in the container after the job; it is
  harmless (and gone with `build.sh rm`).
* `XILINX_ROOT` here is the tools root (`/tools/Xilinx`); scripts that expect
  the per-release directory find it at `$XILINX_ROOT/$XILINX_VERSION`.

## Building as root
With `new -r` the build runs as root. Vivado, Vitis and
`make` run as root without any help. PetaLinux does not: bitbake aborts with
"Do not use Bitbake as root", the Yocto SDK installer with "cannot be
installed as root", each with its own `uid == 0` test.

The image therefore puts thin wrappers (`bin/plnx-wrap`, installed as
`petalinux-build`, `petalinux-config`, `petalinux-create`, ...) in front of
the real tools. As a normal user they only forward. As root they start the
real tool as non-root:

* project owned by a normal user -> the tool runs as that user, so the files
  stay theirs;
* project owned by root -> the tool runs through `bin/fakeuid` (source:
  `fakeuid.c`), a new user namespace in which root is mapped to uid 1000. The
  tool sees uid 1000, the files it writes are owned by root.

Nothing in the PetaLinux install or in the project is modified. For a plain
Yocto / EDF build, prefix the command: `nonroot bitbake <target>`.

`fakeuid` needs user namespaces, which Docker's default seccomp profile
blocks; build containers are therefore created with `seccomp=unconfined`.

Tested with PetaLinux 2022.1 as root on both kinds of project:
`petalinux-create`, `petalinux-config --get-hw-description <xsa>` and a
bitbake run succeed; the same commands without the wrapper fail.

## What is shared with the host
* Network (`network_mode: host`): license servers on `127.0.0.1` are reached
  like from a host process, and PetaLinux/EDF can download sources.
* The codebase (read-write), the Xilinx install (read-only), any `-m` path.

## Notes
* If the codebase's own env script sets `XILINXD_LICENSE_FILE`, that wins for
  builds that source it.
* Not in the image: simulation extras (verilator, cocotb), `sudo`, and
  anything that needs the card (driver load, programming).
