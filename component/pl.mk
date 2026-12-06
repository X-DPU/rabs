# pl.mk -- PL kernels linked with v++ (the system link): rules that depend on the board's shell.
#
# IP cache of the link. vpl's config_ip_cache rewrites the HDL of cached IPs ("renaming
# refs"); on a shell IP whose HDL is IEEE-1735 ciphertext that breaks the envelope
# ("missing rights_digest_method", "modified since encryption"), the link grows past the
# host's memory (530 GB) and dies at write_hwdef with "Fork failed: Cannot allocate memory"
# (opendpu shell, 2026-11-13 and 11-19). A board whose shell has encrypted IP sources therefore links
# without the cache; every other board keeps it.
VPP_IP_CACHE ?= $(if $(RABS_SHELL_ENCRYPTED_IP),--no_ip_cache,--remote_ip_cache ./.rabs_ipcache)
