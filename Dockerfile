# detonationFoam (OpenFOAM-8) for linux/arm64.
#   target dev     : full image with compilers, sources and debug tools (use it to modify/rebuild solvers)
#   target runtime : slim image with only what is needed to run (default tag :latest)
# detonationFoam is cloned from GitHub during the build (no sources are stored in this repository).
# Stages: openfoam (OpenFOAM-8 only, slow, cached separately) -> dev -> runtime. Changing anything about detonationFoam
#             (scripts, ref, CACHEBUST) therefore never rebuilds OpenFOAM.
# Build args: JOBS (parallel jobs, default 4), OPENFOAM_APPS (minimal|all), DO_STRIP (1|0),
#             DETONATIONFOAM_REPO / DETONATIONFOAM_REF (git URL and branch or tag), CACHEBUST (any new value re-clones)

FROM ubuntu:20.04 AS openfoam
ARG DEBIAN_FRONTEND=noninteractive
ARG JOBS=4
ARG OPENFOAM_APPS=minimal
ENV LANG=C.UTF-8 USER=root FOAM_INST_DIR=/opt/OpenFOAM

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential cmake flex libfl-dev bison git ca-certificates curl \
        zlib1g-dev libreadline-dev libncurses-dev libgmp-dev libmpfr-dev \
        libopenmpi-dev openmpi-bin gdb valgrind binutils nano \
    && rm -rf /var/lib/apt/lists/*

# OpenFOAM-8 supports aarch64 natively (WM_ARCH=linuxArm64, system gcc 9, system OpenMPI)
RUN git clone --depth 1 --branch version-8 https://github.com/OpenFOAM/OpenFOAM-8.git /opt/OpenFOAM/OpenFOAM-8
COPY docker/build-openfoam.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/build-openfoam.sh \
    && build-openfoam.sh "$JOBS" "$OPENFOAM_APPS" \
    && find /opt/OpenFOAM -name .git -prune -exec rm -rf {} + \
    && find /opt/OpenFOAM/OpenFOAM-8/src /opt/OpenFOAM/OpenFOAM-8/applications -type d -path "*/Make/linuxArm64GccDPInt32Opt" -prune -exec rm -rf {} + \
    && rm -rf /opt/OpenFOAM/OpenFOAM-8/tutorials /opt/OpenFOAM/OpenFOAM-8/doc /opt/OpenFOAM/OpenFOAM-8/test

WORKDIR /work
CMD ["/bin/bash"]

# ---------------------------------------------------------------------------
FROM openfoam AS dev
ARG DO_STRIP=1
COPY docker/build-detonationfoam.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/build-detonationfoam.sh

ARG DETONATIONFOAM_REPO=https://github.com/JieSun-pku/detonationFoam.git
ARG DETONATIONFOAM_REF=detonationFoam_V1.2_OF8
ARG CACHEBUST=1
RUN echo "clone: $CACHEBUST" > /dev/null \
    && git clone --depth 1 --branch "$DETONATIONFOAM_REF" "$DETONATIONFOAM_REPO" /opt/detonationFoam \
    && (cd /opt/detonationFoam && echo "$DETONATIONFOAM_REPO $DETONATIONFOAM_REF $(git rev-parse HEAD)" | tee /opt/detonationFoam-commit.txt) \
    && rm -rf /opt/detonationFoam/.git \
    && build-detonationfoam.sh \
    && find /opt/detonationFoam -type d -path "*/Make/linux*" -prune -exec rm -rf {} + \
    && if [ "$DO_STRIP" = "1" ]; then \
         find /opt/OpenFOAM/OpenFOAM-8/platforms /root/OpenFOAM -type f -exec strip --strip-unneeded {} + 2>/dev/null || true; \
       fi \
    && echo 'export USER=root' >> /etc/bash.bashrc \
    && echo 'source /opt/OpenFOAM/OpenFOAM-8/etc/bashrc' >> /etc/bash.bashrc

WORKDIR /work
CMD ["/bin/bash"]

# ---------------------------------------------------------------------------
FROM ubuntu:20.04 AS runtime
ARG DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8 USER=root FOAM_INST_DIR=/opt/OpenFOAM

RUN apt-get update && apt-get install -y --no-install-recommends \
        openmpi-bin libopenmpi3 libreadline8 libncurses6 zlib1g libgmp10 libmpfr6 libstdc++6 libgomp1 \
        sed nano ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# OpenFOAM's SYSTEMOPENMPI configuration asks mpicc for the MPI library directory; a tiny stub avoids installing the dev package
RUN printf '#!/bin/sh\nd=$(dirname $(ls /usr/lib/*/openmpi/lib/libmpi.so* 2>/dev/null | head -n 1))\necho "-pthread -L$d -lmpi"\n' \
        > /usr/local/bin/mpicc && chmod +x /usr/local/bin/mpicc

COPY --from=dev /opt/OpenFOAM/OpenFOAM-8/etc       /opt/OpenFOAM/OpenFOAM-8/etc
COPY --from=dev /opt/OpenFOAM/OpenFOAM-8/bin       /opt/OpenFOAM/OpenFOAM-8/bin
COPY --from=dev /opt/OpenFOAM/OpenFOAM-8/platforms /opt/OpenFOAM/OpenFOAM-8/platforms
COPY --from=dev /root/OpenFOAM                     /root/OpenFOAM
COPY --from=dev /opt/detonationFoam/tutorials      /opt/detonationFoam/tutorials
COPY --from=dev /opt/detonationFoam-commit.txt     /opt/detonationFoam-commit.txt
RUN echo 'export USER=root' >> /etc/bash.bashrc \
    && echo 'source /opt/OpenFOAM/OpenFOAM-8/etc/bashrc' >> /etc/bash.bashrc

# fail the build if a shared library is missing (the exit code of -help is ignored on purpose)
RUN bash -c 'export USER=root; source /opt/OpenFOAM/OpenFOAM-8/etc/bashrc; \
    (blockMesh -help | head -n 3); (detonationFoam_V2.0 -help | head -n 3); \
    ! (ldd $FOAM_USER_APPBIN/detonationFoam_V2.0 $FOAM_APPBIN/blockMesh $FOAM_LIBBIN/*.so $FOAM_USER_LIBBIN/*.so 2>/dev/null | grep "not found")'

WORKDIR /work
CMD ["/bin/bash"]
