import LeanPdf.Shell.Gui.Test.Cases.Clipboard
import LeanPdf.Shell.Gui.Test.Cases.Dark
import LeanPdf.Shell.Gui.Test.Cases.Files
import LeanPdf.Shell.Gui.Test.Cases.Marks
import LeanPdf.Shell.Gui.Test.Cases.Open
import LeanPdf.Shell.Gui.Test.Cases.RealFiles
import LeanPdf.Shell.Gui.Test.Cases.Screen
import LeanPdf.Shell.Gui.Test.Cases.Select
import LeanPdf.Shell.Gui.Test.Cases.Settings
import LeanPdf.Shell.Gui.Test.Cases.Shape
import LeanPdf.Shell.Gui.Test.Cases.Side
import LeanPdf.Shell.Gui.Test.Cases.Text
import LeanPdf.Shell.Gui.Test.Cases.View
import LeanPdf.Shell.Gui.Test.Cases.Window
import LeanPdf.Shell.Gui.Test.Corpus
import LeanPdf.Shell.Run.Display
import LeanGtk.Tree.BundledFonts

/-!
# `viewer-gtk-test`: the cases without a display (task 30.15)

Phase 30, Decision D30. **Test-only, never shipped.**

    lake build viewer-gtk-test worker
    viewer-gtk-test [--list] [--jobs=N] [--part=I/N] [--out=DIR] [--corpus=DIR]
        [--pictures] [CASE...]
    viewer-gtk-test --drive=LOG [--session=TITLE|WORD] FILE.pdf      # on a display: `Test/Corpus.lean`

Runs the cases of `cases` that are named, or all; a name that ends with `.` or `*` means all that begin so.
Each case writes its files, and a picture of the window when it fails (with `--pictures` at the end of every
run), into a folder of its own under `--out` (`.lake/build/gui-test`). `--jobs=N` runs `N`
parts at the same time, each in a process of its own; `--part=I/N` is one of them. The exit code is 1 if a
case failed.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf.Shell

/-- **All cases**, in the order of the account (`SRC/DOC/viewer-gtk-differences.md`). -/
def cases : List Case :=
  openCases ++ settingsCases ++ viewCases ++ screenCases ++ shapeCases ++ sideCases ++ selectCases ++ marksCases ++ filesCases ++
    realFilesCases ++ windowCases ++ textCases ++ clipboardCases ++ darkCases

/-- The value of an option `--name=value`. -/
def option (args : List String) (name : String) : Option String :=
  args.findSome? fun a => (a.dropPrefix? s!"--{name}=").map (·.toString)

/-- Whether a name on the command line means this case. -/
def Case.named (c : Case) (name : String) : Bool :=
  c.name == name || c.name.startsWith (name ++ "/") ||
    (name.endsWith "." && c.name.startsWith name) ||
    (name.endsWith "*" && c.name.startsWith (name.dropEnd 1).toString)

/-- Reads `I/N`, `1 ≤ I ≤ N`. -/
def partOf (text : String) : Option (Nat × Nat) := do
  let [i, n] := text.splitOn "/" | none
  let (i, n) := (← i.toNat?, ← n.toNat?)
  if 1 ≤ i && i ≤ n then some (i, n) else none

/-- What became of a case. -/
inductive Outcome where
  /-- It passed. -/
  | passed
  /-- These things were wrong. -/
  | failed (faults : Array String)
  /-- It could not run here. -/
  | skipped (why : String)

/-- Runs a case. -/
def Case.perform (c : Case) (fonts : LeanGtk.LayoutFonts .default) (out : System.FilePath)
    (corpus : Option System.FilePath) (keep : Bool) : IO Outcome := do
  if c.needs == .papers && corpus.isNone then return .skipped "no folder with the pinned papers"
  if c.needs == .pipe && System.Platform.isWindows then return .skipped "Windows has no file that is a pipe"
  let dir := out / c.name.replace "/" "-"
  IO.FS.createDirAll dir
  let faults ← IO.mkRef #[]
  try c.run { fonts, dir, corpus, faults, pictures := ← IO.mkRef 0, keep }
  catch e => faults.modify (·.push (toString e))
  let faults ← faults.get
  return if faults.isEmpty then .passed else .failed faults

/-- Runs cases one after the other and prints what became of them; the numbers of the passed, failed and
skipped ones. -/
def performAll (cs : List Case) (fonts : LeanGtk.LayoutFonts .default) (out : System.FilePath)
    (corpus : Option System.FilePath) (keep : Bool) : IO (Nat × Nat × Nat) := do
  let mut (passed, failed, skipped) := (0, 0, 0)
  let stdout ← IO.getStdout
  for c in cs do
    let start ← IO.monoMsNow
    let r ← c.perform fonts out corpus keep
    let ms := (← IO.monoMsNow) - start
    match r with
    | .passed => passed := passed + 1; stdout.putStrLn s!"ok    {c.name} ({ms} ms)"
    | .skipped why => skipped := skipped + 1; stdout.putStrLn s!"skip  {c.name}: {why}"
    | .failed faults =>
      failed := failed + 1
      stdout.putStrLn s!"FAIL  {c.name} ({ms} ms)"
      for f in faults do stdout.putStrLn s!"      {f}"
    stdout.flush
  return (passed, failed, skipped)

/-- Runs `n` parts at the same time, each in a process of its own, and adds up their last lines. -/
def performParts (n : Nat) (args : List String) : IO (Nat × Nat × Nat) := do
  let exe ← IO.appPath
  let rest := args.filter fun a => !a.startsWith "--jobs="
  let outputs ← (List.range n).mapM fun i => IO.asTask (prio := .dedicated) <| IO.Process.output {
    cmd := exe.toString, args := (s!"--part={i + 1}/{n}" :: rest).toArray }
  let mut (passed, failed, skipped) := (0, 0, 0)
  for t in outputs do
    let r ← IO.ofExcept (← IO.wait t)
    let (text, code) := (r.stdout, r.exitCode)
    unless r.stderr.isEmpty do IO.eprint r.stderr
    let mut sum := none
    for l in text.splitOn "\n" do
      match l.dropPrefix? "part: " with
      | some s => sum := ((s.toString.splitOn " ").filterMap (·.toNat?)) |> some
      | none => unless l.isEmpty do IO.println l
    match sum with
    | some [a, b, d] => (passed, failed, skipped) := (passed + a, failed + b, skipped + d)
    | _ =>
      IO.println s!"FAIL  a part ended with code {code} before it was done"
      failed := failed + 1
  return (passed, failed, skipped)

/-- The last line, and the exit code. -/
def finish (sum : Nat × Nat × Nat) : IO UInt32 := do
  let (passed, failed, skipped) := sum
  IO.println s!"viewer-gtk-test: summary: {passed} passed, {failed} failed, {skipped} skipped"
  return if failed == 0 then 0 else 1

/-- The program. -/
def main (args : List String) : IO UInt32 := do
  if let some code ← actAs then return code
  let names := args.filter (!·.startsWith "--")
  let linked := LeanGtk.Driver.bundledFonts fun f => Run.Display.font f.ctorIdx.toUInt8
  if let some log := option args "drive" then
    match linked, names with
    | .ok fonts, [file] => return ← Corpus.run (← Run.Display.backend) fonts file log (option args "session")
    | _, _ => IO.eprintln "usage: viewer-gtk-test --drive=LOG [--session=TITLE|WORD] FILE.pdf"; return 2
  for n in names do
    unless cases.any (·.named n) do
      IO.eprintln s!"viewer-gtk-test: no case {n} (--list shows them)"; return 2
  let chosen := if names.isEmpty then cases else cases.filter fun c => names.any c.named
  if args.contains "--list" then
    for c in chosen do
      IO.println s!"{c.name}\t{match c.needs with | .nothing => "H" | .worker => "W" | .papers => "W, papers" | .pipe => "W, pipe"}\t{c.what}"
    return 0
  if let some n := (option args "jobs").bind (·.toNat?) then
    if 1 < n then return ← finish (← performParts (min n 16) args)
  let dir : System.FilePath := (option args "corpus").getD "SRC/TEST/corpus/files"
  let corpus := if ← dir.isDir then some dir else none
  let fonts ← match linked with
    | .ok fonts => pure fonts
    | .error e => IO.eprintln s!"viewer-gtk-test: the linked fonts: {e}"; return 3
  let out : System.FilePath := (option args "out").getD ".lake/build/gui-test"
  let keep := args.contains "--pictures"
  match option args "part" with
  | none => finish (← performAll chosen fonts out corpus keep)
  | some text =>
    let some (i, n) := partOf text
      | IO.eprintln s!"viewer-gtk-test: --part={text} is not I/N"; return 2
    let mine := (chosen.zipIdx.filter fun (_, k) => k % n + 1 == i).map (·.1)
    let (passed, failed, skipped) ← performAll mine fonts out corpus keep
    IO.println s!"part: {passed} {failed} {skipped}"
    return if failed == 0 then 0 else 1

end LeanPdf.Shell.Gui.Test
