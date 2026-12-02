#!/bin/bash
# Build detonationFoam (its own Allwmake ignores errors, so the result is verified afterwards).
export USER=root
source /opt/OpenFOAM/OpenFOAM-8/etc/bashrc || exit 1
LOG=/opt/detonationfoam-build.log
D=/opt/detonationFoam/applications/solvers/detonationFoam_V2.0
cd "$D" || exit 1
./Allwmake > "$LOG" 2>&1
(cd ROUNDSchemes && ./Allwmake) >> "$LOG" 2>&1      # optional low-dissipation schemes library
missing=0
for f in "$FOAM_USER_LIBBIN/libdynamicMesh2D.so" "$FOAM_USER_LIBBIN/libdynamicFvMesh2D.so" \
         "$FOAM_USER_LIBBIN/libchemistryModel_DLB.so" "$FOAM_USER_LIBBIN/libfluxSchemes_improved.so" \
         "$FOAM_USER_LIBBIN/libROUNDSchemes.so" "$FOAM_USER_APPBIN/detonationFoam_V2.0"; do
    [ -e "$f" ] || { echo "MISSING: $f"; missing=1; }
done
if [ "$missing" = 1 ]; then echo "DETONATIONFOAM BUILD FAILED, last log lines:"; tail -n 60 "$LOG"; exit 1; fi
echo "detonationFoam build OK"
