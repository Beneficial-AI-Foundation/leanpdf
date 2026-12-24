import Challenge.Definitions.SPECS_FOR_HUMANS.Privacy_and_Security.WhichFilesTheAppTouches

namespace LeanPdf.Proofs

/-- In the model of the Lean programs (the Linux and Windows viewer, the rendering worker and the inspector), a file is read only with a permission given earlier, by an open or save dialog, a file dropped on the window, a confirmation or the command line (next entry), and written only with an earlier writable permission (from a save dialog, a confirmation or an inspector output setting) or directly inside an inspector output folder; questions about a path (does it exist, its size, its full name and so on) name only a permitted path, a name an earlier allowed question returned, or the folder of one of those; an overwrite confirmation names a permitted path; and font files are read only during startup. Permissions are the model's record of where they came from, not proof that a person acted, and folder paths are compared as text. The interpreter that turns these operations into real file access is trusted, and the macOS app's own file access (Swift code) is not covered. -/
theorem fs_ops_user_justified : LeanPdfSpec.fs_ops_user_justified := sorry

/-- In the same model, a command-line permission can only name a path given as a command-line argument (alone or after an equals sign, as in --out=path) or a value an earlier request returned for one of the inspector's output environment variables, and a permission to write also needs the program's settings to allow outputs, which only the inspector's do. Which arguments and variables are present is up to whoever starts the program; the interpreter is trusted to report them faithfully. -/
theorem cliGrant_named : LeanPdfSpec.cliGrant_named := sorry

/-- Every operation the model counts as file access is a read, a write (including creating a folder), a question about a path or the startup font read, so the first entry of this topic covers them all; there is no delete operation. Some operations do further file work inside their own implementation, outside this model: a safe save writes a temporary file and renames it over the original, and random numbers are read from the system's random device. -/
theorem fs_ops_covered : LeanPdfSpec.fs_ops_covered := sorry

/-- The record of files touched that a Lean program keeps lists, in order, every file read, write, folder creation and path question the model issues, plus the font files reported at startup, with nothing added or left out; an attempt that then fails is still listed. File work inside an operation's own implementation (such as a safe save's temporary file) is not listed separately, and the worker keeps its own record, so its font read is not in the viewer's list. Showing the record is the job of the unverified window code, and the macOS window keeps its own log in Swift, checked by tests only, so neither is covered. -/
theorem filesTouched_eq_fsOps : LeanPdfSpec.filesTouched_eq_fsOps := sorry

end LeanPdf.Proofs
