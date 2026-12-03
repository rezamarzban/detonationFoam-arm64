# detonationFoam (branch detonationFoam_V1.2_OF8): observations

Static review of the upstream repository archive plus checks against the OpenFOAM-8 sources. **Nothing was run on arm64 when this
file was written**; the smoke test (`tests/smoke.sh`) in the workflow checks the runtime behaviour.

## Is it affected by the ddtFoam exit-time crash?
The ddtFoam crash came from ddtFoam building modified copies of OpenFOAM classes (`libmybasicThermophysicalModels` etc.) that
define the same static symbols as the stock libraries. detonationFoam's libraries use their own names and type names:

| library | registers | clash with stock OpenFOAM-8? |
|---|---|---|
| `libchemistryModel_DLB` | solvers for `LoadBalancedChemistryModel` | no (stock uses `StandardChemistryModel`, `TDACChemistryModel`) |
| `libfluxSchemes_improved` | `fluxScheme`, HLL, HLLC, HLLCP, Kurganov, Tadmor, AUSMPlus(Up) | no (OpenFOAM-8 has no such classes) |
| `libdynamicMesh2D`, `libdynamicFvMesh2D` | `hexRef82D`, `hexRef8axi`, `dynamicRefineFvMesh2D`, `...Axi` | no |
| `libROUNDSchemes` | ROUND schemes | no |

So the same bug pattern was **not found**. This is a name comparison, not a proof: the smoke test (`help_detonationFoam` vs
`help_rhoCentralFoam`) shows whether the process aborts on exit on arm64.

## Other findings
1. **Missing library in the tutorial.** Its `controlDict` loads `libODE_DLB.so`, which no source in the repository builds (only
   `libchemistryModel_DLB` is built). OpenFOAM-8 prints a "could not load" warning and continues (`dlLibraryTable::open`).
2. **`Allwmake` does not check errors.** A failed `wmake` does not stop the script and the remaining steps still run;
   `ROUNDSchemes` (needed only if used) and the DLBFoam unit tests are not built. `docker/build-detonationfoam.sh` verifies the
   expected libraries and the executable after the build.
3. **Build artifacts committed upstream.** The repository contains `fluxSchemes_improved/Make/linux64IccDPInt32Opt` (about 4.5 MB of
   Intel-compiler build output); it is harmless on arm64 and removed from the image.
4. **Tutorial data.** The tutorial ships `0/` (non-uniform fields from an earlier run, CRLF line endings) and a ready ASCII
   `constant/polyMesh` (20000 cells). OpenFOAM treats CR as white space, but this was not verified at runtime here.
5. **Naming.** The release is V1.2, but directory and executable are `detonationFoam_V2.0`.
6. **Tutorial size.** `decomposeParDict` expects 256 subdomains; `endTime 3e-4`, `maxCo 0.1`, `deltaT 1e-11`, `maxDeltaT 1e-6`: a full
   run is long and intended for a cluster.
7. **OpenFOAM version.** Built for OpenFOAM-8 (Foundation) only; it also links OpenFOAM's `rhoCentralFoam` BC library
   (`-lrhoCentralFoam`), which the Docker build includes.

## Found by the first CI run (build record KMBO6H)
8. **`Allwmake` is not executable upstream.** The clone has no exec bit on the scripts, so `./Allwmake` fails with
   "Permission denied" (and, because upstream ignores errors, nothing is built). `docker/build-detonationfoam.sh` now sets the exec bit,
   strips CRLF from `Allw*`, `Make/files`, `Make/options`, removes x86/Intel-only flags from `Make/options` (logged), and runs
   the scripts through `bash`.
9. **`libROUNDSchemes.so` is optional** in the post-build check (warning only); the other libraries and the solver are required.
