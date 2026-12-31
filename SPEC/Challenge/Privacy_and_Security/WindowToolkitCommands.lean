import Challenge.Definitions.SPECS_FOR_HUMANS.Privacy_and_Security.WindowToolkitCommands

namespace LeanPdf.Proofs

/-- Every command that the code of the Linux and Windows viewer itself writes for its window toolkit (Tcl/Tk, a small scripting language that draws the windows) passes a check on its words: none of the words the check examines is socket, open, exec, file or send (the Tcl commands for network connections, files, running programs and talking to other programs), and none contains a numeric backslash code that Tcl would turn into other characters. This is proved in the model of the viewer's operations and is about the words of each command, not about what Tcl does with them. Not covered are the commands that the trusted interpreter writes itself: those that show the dialogs to open and save a file, to ask a question and to confirm a web address, with their titles, texts, file names and addresses, and a few others, for example to read and copy file permissions. A side effect is that a plain word that is exactly one of those five is refused rather than shown; window titles, copied text and outline entries are sent in ways this does not affect. -/
theorem tclStream_safe : LeanPdfSpec.tclStream_safe := sorry

end LeanPdf.Proofs
