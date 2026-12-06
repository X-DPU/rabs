# pl.mk -- PL kernels linked with v++ (the system link): rules that depend on the platform.
#
# IP cache of the link. vpl's config_ip_cache rewrites the HDL of cached IPs ("renaming
# refs"); on a platform IP whose HDL is IEEE-1735 ciphertext that breaks the envelope
# ("missing rights_digest_method", "modified since encryption"), the link grows past the
# host's memory (530 GB) and dies at write_hwdef with "Fork failed: Cannot allocate memory"
# (opendpu shell, 2026-11-13 and 11-19). A platform with encrypted IP sources therefore links
# without the cache; every other platform keeps it.
VPP_IP_CACHE ?= $(if $(RABS_PLATFORM_ENCRYPTED_IP),--no_ip_cache,--remote_ip_cache ./.rabs_ipcache)
