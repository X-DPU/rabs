# Build environment for Vivado / Vitis / PetaLinux (2022.1 line): every OS
# library and host tool the Xilinx tools need, and nothing else. The tools
# themselves and the codebase are NOT in the image -- they are bind-mounted at
# the same absolute paths as on the host when build.sh creates a build.
# Two variants from this one file (build arg UBUNTU):
#   20.04  Vivado/Vitis/PetaLinux 2022.1 (PetaLinux 2022.1 does not support newer)
#   22.04  Vivado/Vitis 2025.x / 2026.x and the Yocto-based EDF flow that
#          replaces PetaLinux there (Yocto host requirements included)
ARG UBUNTU=20.04
FROM ubuntu:${UBUNTU}

ENV DEBIAN_FRONTEND=noninteractive
RUN dpkg --add-architecture i386 && apt-get update \
 && apt-get install -y --no-install-recommends \
    # --- PetaLinux 2022.1 host requirements (UG1144) -------------------------
    iproute2 gawk python3 build-essential gcc g++ git make net-tools \
    libncurses5-dev zlib1g-dev libssl-dev flex bison libselinux1 gnupg wget \
    diffstat chrpath socat xterm autoconf libtool libtool-bin tar unzip texinfo \
    gcc-multilib g++-multilib automake zlib1g:i386 screen pax gzip cpio \
    python3-pip python3-pexpect xz-utils debianutils iputils-ping python3-git \
    python3-jinja2 libegl1-mesa libsdl1.2-dev pylint rsync bc lsb-release \
    locales file dnsutils tftpd-hpa libtinfo5 patch bzip2 zstd lz4 kmod \
    device-tree-compiler u-boot-tools \
    # --- Vivado / Vitis / Vitis HLS / xsct runtime libraries -----------------
    # (includes everything Vitis' scripts/installLibs.sh installs on Ubuntu, for
    #  2022.1 and 2025.2: libc6-dev-i386 net-tools graphviz make unzip zip g++
    #  libtinfo5 xvfb git libncursesw5 libncurses5-dev)
    libncurses5 libncursesw5 libx11-6 libxext6 libxrender1 libxtst6 libxi6 libxft2 \
    libxss1 libfreetype6 fontconfig libglib2.0-0 libgtk2.0-0 libgtk-3-0 \
    libnss3 libasound2 libgbm1 libpng16-16 libjpeg-turbo8 libyaml-0-2 \
    libc6-dev-i386 ocl-icd-libopencl1 ocl-icd-opencl-dev opencl-headers \
    graphviz uuid-dev libcurl4 xvfb x11-utils \
    # libdebuginfod1: aiecompiler 2026.1 runs readelf with the Vitis tps binutils libraries on
    # LD_LIBRARY_PATH, and those need libdebuginfod.so.1 (ELF generation fails without it)
    libdebuginfod1 \
    # --- Yocto / EDF host requirements (bitbake, gen-machine-conf, sdtgen) ----
    python3-subunit liblz4-tool libacl1 mesa-common-dev python3-yaml \
    python3-distutils python3-venv python3-dev libelf-dev libgmp-dev libmpc-dev \
    # --- rabs (app make system): its README's "Dependency" list --------------
    #   apt: graphviz libgraphviz-dev python3-pip faketime wmctrl opencl-headers
    #   pip: graphviz numpy  -> python3-graphviz python3-numpy
    #   + Vitis installLibs.sh (above); the apps' host code: jsoncpp, jq, cmake
    faketime wmctrl python3-numpy python3-graphviz libgraphviz-dev \
    libjsoncpp-dev jq cmake \
    # --- what the build scripts call ----------------------------------------
    ca-certificates curl openssh-client zip perl time tmux less vim-tiny \
    procps psmisc tzdata gosu \
 # "python" = python3 as on the build hosts (no python2 there either);
 # libidn11 for the 2022.1 tools on 20.04. 'repo' (EDF/manifest checkouts) where packaged.
 && apt-get install -y --no-install-recommends python-is-python3 \
 && . /etc/os-release \
 && case "$VERSION_ID" in 20.04) apt-get install -y --no-install-recommends libidn11 ;; esac \
 && (apt-get install -y --no-install-recommends repo || echo "no repo package on $VERSION_ID") \
 && rm -rf /var/lib/apt/lists/* \
 # PetaLinux requires /bin/sh to be bash and a UTF-8 locale
 && ln -sf /bin/bash /bin/sh \
 && locale-gen en_US.UTF-8

ENV LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

# Current 'repo' launcher (EDF / Yocto layer checkouts), from git-repo's stable
# branch -- the same source each checkout updates repo itself from, so they
# match (Ubuntu's package and the googleapis copy lag behind, and repo then
# warns on every run). /usr/local/bin comes first in PATH.
RUN git clone -q --depth 1 -b stable https://gerrit.googlesource.com/git-repo /tmp/git-repo \
 && install -m 755 /tmp/git-repo/repo /usr/local/bin/repo && rm -rf /tmp/git-repo

COPY env.sh entrypoint.sh job.sh shellrc smoke.sh fakeuid.c /opt/buildenv/
COPY bin/ /opt/buildenv/bin/
# uid 1000 = what root appears as inside `fakeuid` (it keeps HOME=/root)
RUN (getent passwd 1000 >/dev/null || { groupadd -f -g 1000 builder && useradd -u 1000 -g 1000 -m -d /home/builder -s /bin/bash builder; }) \
 && gcc -O2 -Wall -o /opt/buildenv/bin/fakeuid /opt/buildenv/fakeuid.c \
 && chmod 755 /opt/buildenv/*.sh /opt/buildenv/bin/* \
 && mkdir -p /opt/buildenv/logs && chmod 1777 /opt/buildenv/logs \
 && for t in build config create package util devtool boot upgrade; do \
        ln -sf plnx-wrap /opt/buildenv/bin/petalinux-$t; done

ENTRYPOINT ["/opt/buildenv/entrypoint.sh"]
CMD ["bash"]
