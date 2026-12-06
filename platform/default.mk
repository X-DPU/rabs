# default.mk -- rabs defaults, read last (mk/phase/phase_platform.mk): what is still unset after
# the platform, board and component files gets the behaviour rabs had before that layering,
# so a platform nothing describes links exactly as before.
#
# Variables the layers decide (all consumed by mk/phase/phase_hw.mk):
#   RABS_ARM_CU_ADDR  1: mk/script/arm_cu_addr.tcl after the system link (every kernel control
#                     slave gets an ARM M_AXI_FPD and a host CPM address); auto: 1 when
#                     RABS_PLATFORM_ARM; 0: off                       -- mk/component/arm.mk
#   VPP_IP_CACHE      the link's IP-cache flag                         -- mk/component/pl.mk
#   RABS_NOC_PARAMS, PACKAGE_FLAGS, XCLBIN_NAME, BASE_ADDRESS_HEADER, LINK_POST_CMD
#                     package / link knobs (defaults in phase_hw.mk)
RABS_ARM_CU_ADDR ?= 0
VPP_IP_CACHE     ?= --remote_ip_cache ./.rabs_ipcache
