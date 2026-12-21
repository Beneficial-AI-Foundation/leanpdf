/-!
# The worker executable's file name (task 20.3)

Plan.md §6 Phase 20 (Windows port); ledger Decisions 2026-12-15 (20.1) (b). The document worker
is the executable `worker` next to the viewer (and next to the C API's host): `worker.exe` on
Windows, `worker` elsewhere. One definition, used by `Backend.workerExe`
(`LeanPdf.Shell.Run`) and the C API's default (`LeanPdf.Shell.Ffi.V2.openBytes`), and by the
test suites that find the built worker under `.lake/build/bin`.
-/

namespace LeanPdf.Shell.Worker

/-- The file name of an executable called `base` on this platform: `base` with
`System.FilePath.exeExtension` (`"exe"` on Windows, `""` elsewhere, where `addExtension`
leaves the name unchanged). -/
def exeFileName (base : String) : System.FilePath :=
  (base : System.FilePath).addExtension System.FilePath.exeExtension

/-- The worker executable's file name: `worker.exe` on Windows, `worker` elsewhere. -/
def workerFileName : System.FilePath := exeFileName "worker"

#guard workerFileName == (if System.Platform.isWindows then "worker.exe" else "worker")
#guard exeFileName "worker-probe" ==
  (if System.Platform.isWindows then "worker-probe.exe" else "worker-probe")

end LeanPdf.Shell.Worker
