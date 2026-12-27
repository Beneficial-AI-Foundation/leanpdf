import LeanPdf.Shell.Gui.Test.Drive
import LeanPdf.Shell.Run.Display
import LeanPdf.Shell.Run.FilesWin

/-!
# Processes and files for the cases with a real worker or a real disk (tasks 30.15, 30.17b)

Test-only, never shipped. A program in the place of the worker, a worker that is killed or stands still, the rights of a file:
on Linux and macOS `/bin/sh`, `kill`, `chmod` and `stat` make them, on Windows, which has none of these, this program itself
and what Windows brings with it (`icacls`, `powershell`). What can be done with Lean's own `IO` on every system is.

**A program in the place of the worker on Windows** is a copy of this executable with a file `NAME.role` beside it; `main` sees
that file and does what it says (`actAs`). With `LEANPDF_TEST_ROLES=1` the other systems do the same, so that this way can be
tried there.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App

/-- Runs a program in the folder of the case; what it says. Its failure is a fault. -/
def runs (cmd : String) (args : Array String) : Test String := do
  let r ← IO.Process.output { cmd, args, cwd := (← read).dir }
  unless r.exitCode == 0 do fault s!"{cmd} {" ".intercalate args.toList}: {r.stdout} {r.stderr}"
  return r.stdout.trimAscii.toString

/-- Runs a command of the shell in the folder of the case; what it says. Not on Windows. -/
def shell (command : String) : Test String := runs "/bin/sh" #["-c", command]

/-- Runs a command of Windows PowerShell in the folder of the case. -/
def powershell (command : String) : Test String :=
  runs "powershell" #["-NoProfile", "-NonInteractive", "-Command", "$ErrorActionPreference = 'Stop'; " ++ command]

/-! ## Programs in the place of the worker -/

/-- What such a program does. -/
inductive Role where
  /-- It never answers. -/
  | sleeps
  /-- It writes down that it was started, and ends with this code. -/
  | refuses (code : UInt8)
  /-- It writes down that it was started; only every third one becomes the real worker, the others are killed by a signal. A
  copy of this program ends as Windows ends a process that is killed: with `Worker.Stop.windowsKillCode` and without a signal. -/
  | dies
  deriving DecidableEq, Repr

/-- The real worker, for a stand-in to end in. -/
def realWorker : IO System.FilePath := return (← IO.appDir) / Worker.workerFileName

/-- Whether the stand-ins are copies of this program. -/
def byRole : IO Bool := return System.Platform.isWindows || (← IO.getEnv "LEANPDF_TEST_ROLES") == some "1"

/-- The file of a stand-in in which every start leaves a line. -/
def countFile (name : String) : Test System.FilePath := return (← IO.FS.realPath (← read).dir) / s!"{name}.count"

/-- Makes a program that stands in for the worker, and the backend of the runs that use it. -/
def standIn (name : String) (role : Role) : Test Run.Backend := do
  let count ← countFile name
  IO.FS.writeFile count ""
  let folder ← IO.FS.realPath (← read).dir
  let file := folder / (if System.Platform.isWindows then name ++ ".exe" else name)
  let worker ← realWorker
  if ← byRole then
    IO.FS.writeBinFile file (← IO.FS.readBinFile (← IO.appPath))
    let (what, code) := match role with
      | .sleeps => ("sleeps", 0)
      | .refuses code => ("refuses", code.toNat)
      | .dies => ("refuses", Worker.Stop.windowsKillCode.toNat)
    IO.FS.writeFile (folder / s!"{name}.role") s!"{what}\n{code}\n{count}\n"
  else
    IO.FS.writeFile file <| "#!/bin/sh\n" ++ match role with
      | .sleeps => "exec sleep 600\n"
      | .refuses code => s!"echo x >> '{count}'\nexit {code}\n"
      | .dies => s!"echo x >> '{count}'\nn=$(/usr/bin/wc -l < '{count}')\n\
          [ $((n % 3)) = 0 ] || kill -9 $$\nexec /usr/bin/env -i '{worker}' \"$@\"\n"
  IO.setAccessRights file { user := { read := true, write := true, execution := true } }
  return { workerExe := pure file }

/-- **Plays the role that is written beside this executable**, if one is: its exit code. -/
def actAs : IO (Option UInt32) := do
  let note := (← IO.appPath).withExtension "role"
  if !(← note.pathExists) then return none
  let [what, code, count] := (← IO.FS.lines note).toList | return some 99
  match what with
  | "sleeps" => IO.sleep 600000; return some 0
  | "refuses" =>
    IO.FS.withFile count .append (·.putStrLn "x")
    return some ((code.toNat?.getD 99).toUInt32)
  | _ => return some 99

/-! ## Workers that are stopped from outside -/

/-- The worker that runs now, and how many there were. -/
def Drive.worker (d : Drive) : Test (Run.WorkerProc × Nat) := do
  let all ← d.ctx.workers.get
  return (← need "a worker" all.back?, all.size)

/-- Ends a worker at once, as another program or the system does: `SIGKILL`, or `TerminateProcess`. -/
def killed (w : Run.WorkerProc) : IO Unit := do
  if System.Platform.isWindows then
    w.child.kill
    -- `TerminateProcess` returns before the process has ended, and until then the viewer may give it a request.
    discard w.child.wait
  else
    let r ← IO.Process.output { cmd := "/bin/sh", args := #["-c", s!"kill -KILL {w.child.pid}"] }
    unless r.exitCode == 0 do throw (IO.userError s!"kill -KILL {w.child.pid}: {r.stderr}")

/-- Lets a worker stand still: `SIGSTOP`; on Windows its threads are suspended, and those of the confined process that it has
started. -/
def standsStill (w : Run.WorkerProc) : Test Unit := do
  let pid := w.child.pid
  if System.Platform.isWindows then
    discard <| powershell s!"Add-Type -Namespace T -Name N -MemberDefinition \
      '[DllImport(\"ntdll.dll\")] public static extern int NtSuspendProcess(IntPtr h);'; \
      $all = @({pid}) + @(Get-CimInstance Win32_Process -Filter 'ParentProcessId={pid}' | ForEach-Object ProcessId); \
      foreach ($i in $all) \{ $r = [T.N]::NtSuspendProcess([Diagnostics.Process]::GetProcessById($i).Handle); \
        if ($r -ne 0) \{ throw \"NtSuspendProcess $i gave $r\" } }"
  else discard <| shell s!"kill -STOP {pid}"

/-! ## Files -/

/-- The interpreter's side of the viewer as it ships on this system, but for the window. -/
def shipped : IO Run.Backend :=
  if System.Platform.isWindows then return Run.FilesWin.backend .default else Run.Display.backend

/-- The folder of the case as the viewer names it. -/
def folderName : Test String := do (← shipped).realPath (← read).dir.toString

/-- The bytes of a file in the folder of the case. -/
def onDiskNow (name : String) : Test ByteArray := do IO.FS.readBinFile ((← read).dir / name)

/-- Writes a text into a file there. -/
def puts (name text : String) : Test Unit := do IO.FS.writeBinFile ((← read).dir / name) text.toUTF8

/-- Copies a file there. -/
def copies (source target : String) : Test Unit := do IO.FS.writeBinFile ((← read).dir / target) (← onDiskNow source)

/-- The names in a folder of the case, sorted, so that nothing half-written is left. -/
def names (folder : String := ".") : Test (List String) := do
  return ((← ((← read).dir / folder).readDir).toList.map (·.fileName)).mergeSort

/-- Gives what an earlier run left another name. -/
def aside (name old : String) : Test Unit := do
  let dir := (← read).dir
  if ← (dir / name).pathExists then IO.FS.rename (dir / name) (dir / old)

/-- Allows the user everything, or only to read; on Windows this is the mark "read-only". -/
def allows (name : String) (write : Bool) : Test Unit := do
  let r : IO.AccessRight := { read := true, write, execution := write }
  IO.setAccessRights ((← read).dir / name) { user := r, group := { read := true }, other := { read := true } }

/-- What an earlier run left is given back its rights. -/
def fresh (files : List String) : Test Unit := do
  for f in files do
    if ← ((← read).dir / f).pathExists then allows f true

/-- The group of all users, by its number: its name depends on the language of Windows. -/
def everyone : String := "*S-1-1-0"

/-- Closes a folder: no file can be made in it. -/
def shut (folder : String) : Test Unit := do
  if System.Platform.isWindows then discard <| runs "icacls" #[folder, "/deny", everyone ++ ":(WD,AD)"]
  else discard <| shell s!"chmod 555 '{folder}'"

/-- Opens it again. -/
def reopen (folder : String) : Test Unit := do
  if System.Platform.isWindows then discard <| runs "icacls" #[folder, "/remove:d", everyone]
  else discard <| shell s!"chmod 755 '{folder}'"

/-- The rights of a file: octal, or on Windows its access list in words. -/
def rights (name : String) : Test String := do
  if System.Platform.isWindows then
    -- Without the name and the blanks, whose number depends on it.
    let text := (← runs "icacls" #[name]).replace name ""
    return " ".intercalate ((text.splitToList (·.isWhitespace)).filter (!·.isEmpty))
  else shell s!"stat -c %a '{name}' 2> /dev/null || stat -f %Lp '{name}'"

/-- Gives a file rights that a new one would not have, `600` or `640`, or like them on Windows: nothing from the folder,
everything for the user, and with `640` reading for all. What `rights` must say of it. -/
def restrict (name mode : String) : Test String := do
  if System.Platform.isWindows then
    let user := (← IO.getEnv "USERNAME").getD "Administrators"
    discard <| runs "icacls" (#[name, "/inheritance:r", "/grant:r", user ++ ":F"] ++ if mode == "640" then #[everyone ++ ":R"] else #[])
    let own ← rights name
    puts "plain.txt" ""
    check s!"its rights are not those of a new file: {own}" (own != (← rights "plain.txt"))
    return own
  discard <| shell s!"chmod {mode} '{name}'"
  return mode

/-- Makes a symbolic link to `target`, which may be missing. On Windows this needs an administrator, or the mode for
developers. -/
def linkTo (name target : String) : Test Unit := do
  if System.Platform.isWindows then
    aside name (name ++ ".old")
    -- PowerShell makes a link only to what is there, and only with `-Force` in the place of a dead one of an earlier run.
    puts target ""
    discard <| powershell s!"New-Item -Force -ItemType SymbolicLink -Path '{name}' -Target '{target}'"
    aside target (target ++ ".old")
  else discard <| shell s!"ln -sf '{target}' '{name}'"

/-- Whether this user may write everywhere, so that nothing can be closed to him: `root`. -/
def mayAll : Test Bool := do
  if System.Platform.isWindows then return false else return (← shell "id -u") == "0"

end LeanPdf.Shell.Gui.Test
