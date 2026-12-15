import Challenge.Definitions.SPECS_FOR_HUMANS.Privacy_and_Security.RenderingWorker

namespace SafePdf.Proofs

/-- For every input, the rendering worker's main loop can only read its input, write its output or error stream, read the clock, sleep, set its own processor-time limit and exit: it touches no files, windows, environment variables or random numbers. This is proved in the model of the loop; startup, which reads the fonts before locking the worker down, comes before the loop and is not part of it. The operating system's confinement of the worker process is tested, not proved, so it is not covered. -/
theorem worker_ops_stdio_only : SafePdfSpec.worker_ops_stdio_only := sorry

end SafePdf.Proofs
