#!/bin/bash
# Smoke test run INSIDE the image:   smoke.sh <output dir>
# - does a trivial program abort on exit? (help tests; rhoCentralFoam is the control, detonationFoam the interesting one)
# - blockMesh, checkMesh and a few time steps of the shipped 1D tutorial (its own 0/ and polyMesh), serial and parallel (2 processes)
# Every test writes <name>.log and one line to results.tsv:  name <TAB> exit code <TAB> reached "End"? <TAB> first crash line
OUT=${1:-/out}
mkdir -p "$OUT"
RES="$OUT/results.tsv"; : > "$RES"
export USER=root
source /opt/OpenFOAM/OpenFOAM-8/etc/bashrc > "$OUT/env_source.log" 2>&1
set +e

run_test() {   # name command...
    local name=$1; shift
    timeout "${T_LIMIT:-1200}" "$@" > "$OUT/$name.log" 2>&1
    local rc=$?
    local reached=no
    grep -q '^End' "$OUT/$name.log" && reached=yes
    local sig
    sig=$(grep -m1 -E "Error in|SIGSEGV|SIGABRT|SIGFPE|FATAL|Segmentation|core dumped|corrupted|invalid" "$OUT/$name.log" | cut -c1-160)
    printf '%s\t%s\t%s\t%s\n' "$name" "$rc" "$reached" "$sig" >> "$RES"
    echo "[smoke] $name: exit $rc, End=$reached"
}

{
    uname -a; echo "arch: $(uname -m)"; head -3 /etc/os-release
    ldd --version | head -1
    echo; env | grep -E '^(WM_|FOAM_|MPI_)' | sort
    echo; ls -l "$(which detonationFoam_V2.0)" "$FOAM_LIBBIN/libOpenFOAM.so" 2>&1
    md5sum "$(which detonationFoam_V2.0)" "$FOAM_LIBBIN/libOpenFOAM.so" 2>&1
} > "$OUT/sysinfo.log" 2>&1
ldd "$(which detonationFoam_V2.0)" 2>&1 | sed 's/ (0x[0-9a-f]*)//' | sort > "$OUT/ldd_detonationFoam.txt"

# ---------------------------------------------------------------- 1. exit behaviour of trivial runs
run_test help_blockMesh        blockMesh -help
run_test help_rhoCentralFoam   rhoCentralFoam -help
run_test help_detonationFoam   detonationFoam_V2.0 -help

# ---------------------------------------------------------------- 2. the shipped tutorial (short)
TUT=/opt/detonationFoam/tutorials/1D_NH3_O2_cracking_0.3_detonation
if [ ! -d "$TUT" ]; then echo "tutorial not found: $TUT" > "$OUT/error.txt"; exit 0; fi
rm -rf /tmp/case && cp -r "$TUT" /tmp/case
cd /tmp/case

# blockMesh utility test on a copy (the tutorial ships a ready polyMesh, which must stay untouched)
rm -rf /tmp/bm && cp -r /tmp/case /tmp/bm && rm -rf /tmp/bm/constant/polyMesh /tmp/bm/0
run_test blockMesh   bash -c 'cd /tmp/bm && blockMesh'

# the shipped tutorial has 0/ and constant/polyMesh; only if 0/ is missing write a minimal set (air, 1 atm, 300 K)
if [ ! -d /tmp/case/0 ]; then
    mkdir -p /tmp/case/0
    walls="inlet outlet bottom top"
    field() {   # name class dimensions internalValue wallType
        {
            echo "FoamFile { version 2.0; format ascii; class $2; object $1; }"
            echo "dimensions $3;"
            echo "internalField uniform $4;"
            echo "boundaryField"
            echo "{"
            for p in $walls; do echo "    $p { type $5; }"; done
            echo "    frontAndBack { type empty; }"
            echo "}"
        } > "/tmp/case/0/$1"
    }
    field p        volScalarField "[1 -1 -2 0 0 0 0]" 101325 zeroGradient
    field T        volScalarField "[0 0 0 1 0 0 0]"   300    zeroGradient
    field U        volVectorField "[0 1 -1 0 0 0 0]"  "(0 0 0)" noSlip
    field Ydefault volScalarField "[0 0 0 0 0 0 0]"   0      zeroGradient
    field O2       volScalarField "[0 0 0 0 0 0 0]"   0.23   zeroGradient
    field N2       volScalarField "[0 0 0 0 0 0 0]"   0.77   zeroGradient
    echo "0/ was missing: minimal fields written" > "$OUT/note_fields.txt"
fi
run_test checkMesh   bash -c 'cd /tmp/case && checkMesh'

sed -i 's/^endTime .*/endTime 5e-10;/; s/^writeInterval.*/writeInterval 5e-10;/' /tmp/case/system/controlDict
cp -r /tmp/case /tmp/case_par

run_test solver_serial bash -c 'cd /tmp/case && detonationFoam_V2.0'

# parallel: 2 processes
# (a fresh decomposeParDict: the shipped one wants 256 subdomains and may use a method that is not built, e.g. scotch)
cat > /tmp/case_par/system/decomposeParDict <<'D'
FoamFile { version 2.0; format ascii; class dictionary; object decomposeParDict; }
numberOfSubdomains 2;
method simple;
simpleCoeffs { n (2 1 1); delta 0.001; }
D
run_test decomposePar bash -c 'cd /tmp/case_par && decomposePar -force'
run_test solver_parallel bash -c 'cd /tmp/case_par && mpirun --allow-run-as-root --oversubscribe -np 2 detonationFoam_V2.0 -parallel'
run_test reconstructPar bash -c 'cd /tmp/case_par && reconstructPar -latestTime'

# ---------------------------------------------------------------- 3. diagnostics if the trivial run aborts on exit
rc_help=$(awk -F'\t' '$1=="help_detonationFoam"{print $2}' "$RES")
if [ -n "$rc_help" ] && [ "$rc_help" != "0" ]; then
    (command -v gdb && command -v valgrind) > /dev/null || (apt-get update -qq && apt-get install -y -qq gdb valgrind binutils) > "$OUT/apt_diag.log" 2>&1
    run_test gdb_help        gdb -batch -ex run -ex bt --args detonationFoam_V2.0 -help
    run_test valgrind_help   valgrind --num-callers=30 --error-limit=no detonationFoam_V2.0 -help
    LD_DEBUG=bindings detonationFoam_V2.0 -help 2>&1 | grep -E "^ +[0-9]+: binding file" | head -n 400 > "$OUT/bindings.txt"
fi

mkdir -p "$OUT/solver_logs"
cp /tmp/case/log.* /tmp/case_par/log.* "$OUT/solver_logs/" 2> /dev/null
ls /tmp/case > "$OUT/time_dirs.txt" 2>&1
echo "[smoke] finished"
echo; column -t -s$'\t' "$RES" 2> /dev/null || cat "$RES"
exit 0
