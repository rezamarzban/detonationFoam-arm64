#!/bin/bash
# Build OpenFOAM-8 inside the image.   build-openfoam.sh <jobs> <minimal|all>
#   minimal: all libraries (src) + the utilities and the rhoCentralFoam libs that detonationFoam needs (~1-2 h on 4 cores)
#   all    : OpenFOAM's own ./Allwmake (all solvers and utilities, several hours)
JOBS=${1:-4}
MODE=${2:-minimal}
LOG=/opt/openfoam-build.log
export USER=root

fail() {   # message: print the first errors of the build log, resources, then stop
    echo "$1"
    echo "---- first errors in $LOG ----"
    grep -n -m 12 -B3 -A12 -E "error:|Error [0-9]+|\*\*\* |undefined reference|cannot find -l|No such file|not found|Allwmake error|Killed|internal compiler" "$LOG" | cut -c1-300
    echo "---- last log lines ----"; tail -n 30 "$LOG" | cut -c1-300
    echo "---- resources ----"; df -h / | tail -n 1; free -m | head -n 2
    exit 1
}
source /opt/OpenFOAM/OpenFOAM-8/etc/bashrc || exit 1
cd "$WM_PROJECT_DIR" || exit 1
echo "WM_OPTIONS=$WM_OPTIONS  gcc=$(gcc -dumpfullversion)  mode=$MODE  jobs=$JOBS" | tee "$LOG"

# the C++ flex header (surfMesh and others use "flex -+"); on Ubuntu it is in libfl-dev, not in flex
[ -f /usr/include/FlexLexer.h ] || { echo "MISSING /usr/include/FlexLexer.h (install libfl-dev)"; exit 1; }

# wmake helper programs (wmkdep, dirToString): OpenFOAM's top-level Allwmake builds them first; the minimal mode skips that
# script, so build them here (without wmkdep nothing else compiles)
(cd wmake/src && make) >> "$LOG" 2>&1
if [ ! -x "$WM_DIR/platforms/$WM_ARCH$WM_COMPILER/wmkdep" ]; then
    fail "WMAKE TOOLS BUILD FAILED (wmkdep missing)"
fi

# scotch: OpenFOAM's default config points at a ThirdParty directory that does not exist here, so src/parallel/decompose tries to
# build scotchDecomp and stops with "scotch.h: No such file" (wmake -all stops at the first error, so nothing after it is built).
# An empty SCOTCH_ARCH_PATH makes OpenFOAM skip scotchDecomp/ptscotchDecomp (the simple and hierarchical methods remain).
cat > "$WM_PROJECT_DIR/etc/config.sh/scotch" <<'CFG'
export SCOTCH_VERSION=scotch-none
export SCOTCH_ARCH_PATH=
CFG

if [ "$MODE" = "all" ]; then
    ./Allwmake -j"$JOBS" -q -k >> "$LOG" 2>&1
else
    (cd src && ./Allwmake -j"$JOBS" -q -k) >> "$LOG" 2>&1
    # stop early with the errors if a library of src was not built (saves hours of failing utilities)
    for lib in OpenFOAM fileFormats surfMesh triSurface meshTools finiteVolume lagrangian dynamicMesh \
               genericPatchFields conversion sampling ODE specie fluidThermophysicalModels reactionThermophysicalModels \
               chemistryModel momentumTransportModels thermophysicalTransportModels fluidThermoMomentumTransportModels \
               psiReactionThermophysicalTransportModels combustionModels dynamicFvMesh topoChangerFvMesh fvOptions; do
        if [ ! -e "$FOAM_LIBBIN/lib$lib.so" ]; then
            fail "OPENFOAM LIBRARIES BUILD FAILED: first missing library is lib$lib.so"
        fi
    done
    for d in \
        applications/utilities/mesh/generation/blockMesh \
        applications/utilities/mesh/manipulation/checkMesh \
        applications/utilities/mesh/manipulation/createPatch \
        applications/utilities/mesh/manipulation/transformPoints \
        applications/utilities/mesh/manipulation/renumberMesh \
        applications/utilities/mesh/manipulation/topoSet \
        applications/utilities/mesh/manipulation/subsetMesh \
        applications/utilities/mesh/conversion/gmshToFoam \
        applications/utilities/mesh/conversion/fluentMeshToFoam \
        applications/utilities/mesh/conversion/ideasUnvToFoam \
        applications/utilities/preProcessing/setFields \
        applications/utilities/preProcessing/mapFields \
        applications/utilities/preProcessing/mapFieldsPar \
        applications/utilities/parallelProcessing/decomposePar \
        applications/utilities/parallelProcessing/reconstructPar \
        applications/utilities/postProcessing/dataConversion/foamToVTK \
        applications/utilities/miscellaneous/foamDictionary \
        applications/utilities/miscellaneous/foamListTimes \
        applications/solvers/compressible/rhoCentralFoam
    do
        echo "=== $d" >> "$LOG"
        if [ -x "$d/Allwmake" ]; then (cd "$d" && ./Allwmake) >> "$LOG" 2>&1; else (cd "$d" && wmake) >> "$LOG" 2>&1; fi
    done
fi

# verify; the OpenFOAM build scripts do not fail loudly
missing=0
for f in "$FOAM_LIBBIN/libfiniteVolume.so" "$FOAM_LIBBIN/libOpenFOAM.so" "$FOAM_LIBBIN/librhoCentralFoam.so" \
         "$FOAM_LIBBIN/libchemistryModel.so" "$FOAM_LIBBIN/libfluidThermoMomentumTransportModels.so" \
         "$FOAM_APPBIN/blockMesh" "$FOAM_APPBIN/setFields" "$FOAM_APPBIN/decomposePar" "$FOAM_APPBIN/foamToVTK"; do
    [ -e "$f" ] || { echo "MISSING: $f"; missing=1; }
done
if [ "$missing" = 1 ]; then fail "OPENFOAM BUILD FAILED (see MISSING lines above)"; fi
echo "OpenFOAM build OK"
