# misc/exec.mk -- where a rabs build runs (read first, by phase/phase_init.mk).
#
# Without the local file $(RABS_CONF) (default .rabs.conf next to the app
# Makefile, never committed) nothing here does anything: rabs builds in the
# calling shell exactly as it always did. `make rabs-config` writes the file
# (from the environment found then) and changes it (script/rabs_exec.sh):
#
#   RABS_EXEC=host     build in the calling shell -- the original behaviour.
#                      Only if that shell has no Vitis set up (no XILINX_VITIS)
#                      is the configured toolchain sourced for the build.
#   RABS_EXEC=docker   build in this tree's build container: the whole make
#                      invocation is re-run inside it (goals, VAR=value, -j, -k)
#                      and nothing else of rabs is read on the host. The build
#                      runs as you (identity passthrough: same user, uid, gid,
#                      groups and umask), so its files are yours on the host.
#
# plus the toolchain (RABS_XILINX_ROOT, RABS_XILINX_VERSION, RABS_PETALINUX_ROOT)
# and the license servers (RABS_LICENSE, exported as XILINXD_LICENSE_FILE).
# Any setting can be overridden for one run: make all RABS_EXEC=host
#
# Setup targets (always on the host):
#   rabs-config [KEY=VALUE...]   show / change the settings
#   rabs-shell                   shell in the build container
#   rabs-stop                    stop the job running in the build container

RABS_CONF    ?= .rabs.conf
RABS_EXEC_SH := mk/script/rabs_exec.sh
RABS_SETUP_GOALS := rabs-config rabs-shell rabs-stop
# targets that open a program on your desktop (editor, file browser): never
# forwarded, they run on the host as before
RABS_HOST_GOALS  := subl_project gen_subl_project display_topo

RABS_CONF_FOUND := $(wildcard $(RABS_CONF))
ifneq ($(RABS_CONF_FOUND),)
include $(RABS_CONF)
endif

# no settings file: host, untouched
RABS_EXEC_MODE := $(or $(strip $(RABS_EXEC)),host)
ifeq ($(filter host docker,$(RABS_EXEC_MODE)),)
$(error rabs: RABS_EXEC='$(RABS_EXEC)': use host or docker)
endif
ifeq ($(RABS_EXEC_MODE)$(RABS_CONF_FOUND),docker)
ifeq ($(filter rabs-config,$(MAKECMDGOALS)),)
$(error rabs: RABS_EXEC=docker needs the settings file $(RABS_CONF): run 'make rabs-config RABS_EXEC=docker RABS_DOCKER=<path to build.sh>' first)
endif
endif

ifneq ($(and $(RABS_CONF_FOUND),$(strip $(RABS_LICENSE))),)
export XILINXD_LICENSE_FILE := $(strip $(RABS_LICENSE))
endif

# inside a build container (control/vivado) builds always run right here
RABS_IN_CONTAINER := $(if $(wildcard /run/buildenv.ready),1)

RABS_GOALS   := $(or $(MAKECMDGOALS),rabs-default-goal)
RABS_FORWARD :=
ifneq ($(filter-out $(RABS_SETUP_GOALS) $(RABS_HOST_GOALS),$(RABS_GOALS)),)
  ifeq ($(RABS_EXEC_MODE),docker)
    ifeq ($(RABS_IN_CONTAINER),)
      RABS_FORWARD := docker
    endif
  else ifeq ($(XILINX_VITIS)$(RABS_IN_ENV),)
    ifneq ($(and $(RABS_CONF_FOUND),$(strip $(RABS_XILINX_ROOT))),)
      RABS_FORWARD := host
    endif
  else ifneq ($(and $(XILINX_VITIS),$(strip $(RABS_XILINX_VERSION))),)
    ifeq ($(findstring $(strip $(RABS_XILINX_VERSION)),$(XILINX_VITIS)),)
      $(warning rabs: building with XILINX_VITIS=$(XILINX_VITIS) from the calling shell; $(RABS_CONF) says $(strip $(RABS_XILINX_VERSION)))
    endif
  endif
endif

# Command-line variables (VAR=value), each one shell-quoted: MAKEOVERRIDES
# does not escape spaces inside values (make 4.2).
rabs_q          = '$(subst ','\'',$(1))'
RABS_CMDLINE    := $(foreach v,$(sort $(.VARIABLES)),$(if $(filter command line,$(origin $(v))),$(v)))
RABS_CMDLINE_Q  := $(foreach v,$(RABS_CMDLINE),$(call rabs_q,$(v)=$($(v))))
RABS_SETTINGS_Q := $(foreach v,$(filter RABS_%,$(RABS_CMDLINE)),$(call rabs_q,$(v)=$($(v))))

# The re-run gets the goals, the command-line variables, -j and the one-letter
# flags -n -k -s -i -B (recursive: make 4.2 shows -j in MAKEFLAGS only while
# recipes run). The forward recipe is marked `+`, so `make -n` re-runs as
# `make -n` there and shows the real commands.
rabs_mflags     = $(filter-out -%,$(firstword $(MAKEFLAGS)))
RABS_FWD_FLAGS  = $(filter -j%,$(MAKEFLAGS)) \
                  $(foreach f,n k s i B,$(if $(findstring $(f),$(rabs_mflags)),-$(f)))

.PHONY: $(RABS_SETUP_GOALS)

ifneq ($(RABS_FORWARD),)
.PHONY: $(RABS_GOALS) rabs-forward
$(RABS_GOALS): rabs-forward ; @:
rabs-forward:
	+@$(RABS_EXEC_SH) $(RABS_FORWARD) $(RABS_CONF) $(RABS_SETTINGS_Q) -- \
	    make $(strip $(RABS_FWD_FLAGS)) -C $(CURDIR) $(MAKECMDGOALS) $(RABS_CMDLINE_Q)
endif

rabs-config:
	@$(RABS_EXEC_SH) config $(RABS_CONF) $(RABS_SETTINGS_Q)
rabs-shell:
	@$(RABS_EXEC_SH) shell $(RABS_CONF)
rabs-stop:
	@$(RABS_EXEC_SH) stop $(RABS_CONF)

# Re-running elsewhere: the forward rule is the default goal. Otherwise the
# setup targets above must not become it -- the next rule of rabs does.
ifneq ($(RABS_FORWARD),)
.DEFAULT_GOAL := rabs-default-goal
else
.DEFAULT_GOAL :=
endif
