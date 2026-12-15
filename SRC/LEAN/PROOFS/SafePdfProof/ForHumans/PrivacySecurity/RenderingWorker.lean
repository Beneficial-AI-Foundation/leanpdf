import SafePdf.Shell.Worker.Serve
import SPECS_FOR_HUMANS.«Privacy & Security».RenderingWorker

/-!
# Proofs of the Privacy & Security primary specs: RenderingWorker

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`SafePdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».RenderingWorker` is proved here under the same
name in `SafePdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.worker_ops_stdio_only` holds: it is
`SafePdf.Shell.Worker.Serve.worker_ops_stdio_only`. -/
theorem worker_ops_stdio_only : SafePdfSpec.worker_ops_stdio_only :=
  @SafePdf.Shell.Worker.Serve.worker_ops_stdio_only

end SafePdf.Proofs
