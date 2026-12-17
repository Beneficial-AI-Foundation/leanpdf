import LeanPdf.Shell.Main

/-!
# Root of the `inspect` executable (Plan.md §10 `SRC/LEAN/CODE/LeanPdf/Shell/`)

Executable roots live in `SRC/LEAN/APPS/`, outside the `LeanPdf` library: Lake counts every module
under a library's root as that library's module (`LeanLibConfig.isBuildableModule`), so a root
under `SRC/LEAN/CODE/LeanPdf/` would be both a library module and an executable root, which probe-lean
(VeriLib's atomizer) rejects. The code stays in `LeanPdf.Shell.Main`.
-/

/-- Entry point of the `inspect` executable. -/
def main (args : List String) : IO UInt32 :=
  LeanPdf.Shell.inspectMain args
