#!/bin/bash
# Build OpenFOAM-8 inside the image.   build-openfoam.sh <jobs> <minimal|all>
#   minimal: all libraries (src) + the utilities and the rhoCentralFoam libs that detonationFoam needs (~1-2 h on 4 cores)
#   all    : OpenFOAM's own ./Allwmake (all solvers and utilities, several hours)
JOBS=${1:-4}
MODE=${2:-minimal}
LOG=/opt/openfoam-build.log
export USER=root
source /opt/OpenFOAM/OpenFOAM-8/etc/bashrc || exit 1
cd "$WM_PROJECT_DIR" || exit 1
echo "WM_OPTIONS=$WM_OPTIONS  gcc=$(gcc -dumpfullversion)  mode=$MODE  jobs=$JOBS" | tee "$LOG"

if [ "$MODE" = "all" ]; then
    ./Allwmake -j"$JOBS" -q >> "$LOG" 2>&1
else
    (cd src && ./Allwmake -j"$JOBS" -q) >> "$LOG" 2>&1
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
if [ "$missing" = 1 ]; then echo "OPENFOAM BUILD FAILED, last log lines:"; tail -n 60 "$LOG"; exit 1; fi
echo "OpenFOAM build OK"
