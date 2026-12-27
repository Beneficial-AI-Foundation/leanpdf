import LeanPdf.Shell.Gui.Test.Answers

/-!
# Cases: opening a file, the start and the end (task 30.15)

Test-only, never shipped.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf.Shell

/-- The cases of this file. -/
def openCases : List Case := [
  { name := "gui.open.basic", needs := .worker
    what := "a file is opened, its pages are drawn by the worker, Page Down goes on"
    run := do
      onFile (← (squares 2).save "two.pdf") fun d => do
        d.showsPage 0
        d.reads "page 1/2"
        same "title" (← d.title) "two.pdf - page 1/2 - LeanPDF"
        d.key .end
        d.calm
        d.showsPage 1
        same "title" (← d.title) "two.pdf - page 2/2 - LeanPDF" }]

end LeanPdf.Shell.Gui.Test
