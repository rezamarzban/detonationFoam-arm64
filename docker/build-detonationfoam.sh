#!/bin/bash
# Build detonationFoam. Upstream's own Allwmake ignores errors, so the result is verified afterwards.
export USER=root
source /opt/OpenFOAM/OpenFOAM-8/etc/bashrc || exit 1
SRC=/opt/detonationFoam
LOG=/opt/detonationfoam-build.log
D=$SRC/applications/solvers/detonationFoam_V2.0

fail() {   # message: show what was built, the first compiler/linker errors, the last log lines, then stop
    echo "$1"
    echo "---- libraries/applications present in the user dirs ----"
    ls "$FOAM_USER_LIBBIN" "$FOAM_USER_APPBIN" 2>&1 | head -n 40
    echo "---- first errors in $LOG ----"
    grep -n -m 12 -B3 -A12 -E "error:|Error [0-9]+|\*\*\* |undefined reference|cannot find -l|No such file|Permission denied|not found|Killed|internal compiler" "$LOG" | cut -c1-300
    echo "---- last log lines ----"; tail -n 40 "$LOG" | cut -c1-300
    exit 1
}

if [ ! -d "$D" ]; then
    echo "solver directory not found: $D"; find "$SRC" -maxdepth 4 -type d | head -n 60; exit 1
fi
: > "$LOG"

# 1. upstream ships Allwmake/Allclean/... without the executable bit ("Permission denied"); the scripts also call each other
find "$SRC" -type f \( -name 'Allw*' -o -name 'Allclean' -o -name 'Allrun*' \) -exec chmod +x {} +

# 2. Windows line endings (CRLF) break shebangs and make's line continuations in Make/files and Make/options
find "$SRC" -type f \( -name 'Allw*' -o -path '*/Make/files' -o -path '*/Make/options' \) -exec sed -i 's/\r$//' {} +

# 3. x86-only / Intel-compiler flags in Make/options would stop g++ on aarch64 ("unrecognized command line option")
X86='-xHost|-xCORE-AVX[0-9]*|-xAVX[0-9]*|-msse[0-9._a-z]*|-mavx[0-9a-z]*|-mfma|-march=[A-Za-z0-9_.+-]+|-mtune=[A-Za-z0-9_.+-]+|-qopenmp|-ipo|-no-prec-div|-no-prec-sqrt'
for f in $(grep -rlE -e "(^|[[:space:]])($X86)([[:space:]]|\\\\|$)" --include=options "$SRC" 2>/dev/null); do
    echo "removing x86-only flags from $f" | tee -a "$LOG"
    grep -nE -e "($X86)" "$f" >> "$LOG"
    # two passes: adjacent flags share their separating space, so one pass can miss every second flag
    sed -i -E -e "s/(^|[[:space:]])($X86)([[:space:]]|\\\\|$)/\1\3/g" -e "s/(^|[[:space:]])($X86)([[:space:]]|\\\\|$)/\1\3/g" "$f"
done

# 4. build (upstream scripts, run through bash so a lost exec bit cannot matter)
cd "$D" || exit 1
bash ./Allwmake >> "$LOG" 2>&1
if [ -d ROUNDSchemes ]; then    # optional low-dissipation schemes library
    if [ -f ROUNDSchemes/Allwmake ]; then (cd ROUNDSchemes && bash ./Allwmake) >> "$LOG" 2>&1
    else (cd ROUNDSchemes && wmake libso) >> "$LOG" 2>&1; fi
fi

# 5. verify: required parts stop the build, optional ones only warn
missing=0
for f in "$FOAM_USER_LIBBIN/libdynamicMesh2D.so" "$FOAM_USER_LIBBIN/libdynamicFvMesh2D.so" \
         "$FOAM_USER_LIBBIN/libchemistryModel_DLB.so" "$FOAM_USER_LIBBIN/libfluxSchemes_improved.so" \
         "$FOAM_USER_APPBIN/detonationFoam_V2.0"; do
    [ -e "$f" ] || { echo "MISSING: $f"; missing=1; }
done
[ -e "$FOAM_USER_LIBBIN/libROUNDSchemes.so" ] || echo "WARNING: libROUNDSchemes.so not built (optional, only needed if the ROUND schemes are used)"
if [ "$missing" = 1 ]; then fail "DETONATIONFOAM BUILD FAILED"; fi
echo "detonationFoam build OK"
