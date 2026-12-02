# detonationfoam-arm64

Docker images of [detonationFoam](https://github.com/JieSun-pku/detonationFoam) (branch `detonationFoam_V1.2_OF8`: OpenFOAM-8,
gaseous detonation solver with DLBFoam load balancing) for **linux/arm64**, built on GitHub Actions.

* OpenFOAM-8 is built from source (it supports `aarch64` natively: `WM_ARCH=linuxArm64`, system gcc 9, system OpenMPI).
* detonationFoam is **cloned from GitHub inside the image build** (`git clone --depth 1 --branch <ref>`) and compiled; no solver
  sources are stored in this repository. The cloned commit is recorded in `/opt/detonationFoam-commit.txt`.
* Two images are pushed to GitHub Container Registry:

| tag | content |
|---|---|
| `:latest` | slim runtime image: OpenFOAM-8 libraries/utilities, compiled detonationFoam, tutorial; no compilers |
| `:dev` | everything: compilers, OpenFOAM sources, gdb, valgrind (use it to modify and rebuild solvers) |

## Build (GitHub Actions)
Actions -> **build-detonationfoam-arm64** -> Run workflow. Inputs:
`openfoam_apps` (`minimal` = all libraries plus the utilities detonationFoam needs, about 1-2 h on the 4-core arm64 runner;
`all` = OpenFOAM's full `Allwmake`, several hours), `jobs`, and `detonationfoam_ref` (branch or tag to clone, default
`detonationFoam_V1.2_OF8`). Afterwards make the package `detonationfoam` (both tags) **Public** in the package settings.
The job also runs `tests/smoke.sh` in both images and uploads `smoke-latest` / `smoke-dev` artifacts.

Local build (needs an arm64 machine; emulation is very slow):
```
docker build --target runtime --build-arg DETONATIONFOAM_REF=detonationFoam_V1.2_OF8 -t detonationfoam .
```
Other build args: `JOBS`, `OPENFOAM_APPS`, `DO_STRIP`, `DETONATIONFOAM_REPO` (e.g. your fork), `CACHEBUST` (change it to re-clone
without rebuilding OpenFOAM).

## Run
```
podman pull ghcr.io/<owner>/detonationfoam:latest
podman run -it --rm -v $HOME/work:/work ghcr.io/<owner>/detonationfoam:latest
# inside the container (the OpenFOAM-8 environment is loaded automatically):
cp -r /opt/detonationFoam/tutorials/1D_NH3_O2_cracking_0.3_detonation /work/case && cd /work/case
detonationFoam_V2.0            # the tutorial ships 0/ and a ready mesh in constant/polyMesh
```
The solver executable is `detonationFoam_V2.0` (the release is called V1.2). The equations are selected in
`constant/solverTypeProperties` (`Euler`, `NS_Sutherland`, `NS_mixtureAverage`). The tutorial is set up for 256 subdomains and runs
to 300 microseconds: edit `system/decomposeParDict` and `endTime` for a quick test on a phone or laptop.

## Smoke test
`tests/smoke.sh <outdir>` (run inside the image) records, per step, the exit code, whether the log reached `End`, and the first
crash line in `results.tsv`: `-help` of blockMesh, rhoCentralFoam and detonationFoam (does a trivial program abort on exit?),
`blockMesh` and `checkMesh`, a few time steps of the 1D tutorial serial and with 2 MPI processes. If `detonationFoam_V2.0 -help`
fails it also collects gdb, valgrind and `LD_DEBUG` output.

## Files
```
Dockerfile                      multi-stage: dev, runtime (clones and builds detonationFoam)
docker/build-openfoam.sh        builds OpenFOAM-8 and verifies the result
docker/build-detonationfoam.sh  builds detonationFoam (its Allwmake ignores errors) and verifies the result
tests/smoke.sh                  tests run in the image
.github/workflows/build.yml     build, push, smoke test
KNOWN_ISSUES.md                 observations about detonationFoam
```

Please cite the detonationFoam paper (J. Sun et al., Computer Physics Communications 292 (2023) 108859) if you publish results.
This repository is not affiliated with the detonationFoam or OpenFOAM authors.
