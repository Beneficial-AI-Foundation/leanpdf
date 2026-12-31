import Challenge.Definitions.SPECS_FOR_HUMANS.Privacy_and_Security.LocalDisplay

namespace LeanPdf.Proofs

/-- This is about the additional viewer built on the lean-gtk window toolkit, not about the Tcl/Tk viewer or the macOS app. In the model of a program with that viewer's settings, every operation labelled as window or display work that is let through belongs to a short fixed list: connect to the display server, read from it, write to it, wait for it, close it, share picture memory with it, call the macOS or Windows window functions, note that a file chooser opened or closed, or report what the user answered in the viewer's window. None of them is a Tcl/Tk operation. An operation that uses a display connection uses one that the program opened earlier in the same run by giving a display number; no operation has a place for the name of another computer. That the number leads to the display server of this computer, and that the macOS and Windows functions do what their names say, is up to the interpreter and the system's window code, which are trusted and lie outside the proof. The theorem says nothing about what is sent to the display server, or what that server does with it. -/
theorem display_ops_local : LeanPdfSpec.display_ops_local := sorry

end LeanPdf.Proofs
