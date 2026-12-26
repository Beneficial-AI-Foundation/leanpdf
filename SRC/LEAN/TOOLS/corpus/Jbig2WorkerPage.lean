import LeanPdf.Shell.Worker.Client
import LeanPdf.Shell.App.Budget

/-!
# Source-PDF page comparison (JBIG2 Plan §9)

The production viewer client sends the original document bytes to the confined worker.
Ordinary invocations use bounded repair. The optional final flag selects strict
user authentication and reads the raw password from stdin through EOF.
Only the client writes the returned RGBA to disk. Page numbers in the corpus report start at 1.
-/

open LeanPdf.Shell.Worker

/-- Render with the default budgets, default layers and no extra rotation or font substitution. -/
def main (args : List String) : IO Unit := do
  let worker :: pdf :: pageArg :: scaleArg :: output :: opts := args
    | throw <| IO.userError "expected worker, PDF, one-based page, scale denominator, RGBA path"
  unless opts.isEmpty || opts == ["--user-password-stdin"] do
    throw <| IO.userError "invalid corpus client option"
  let some page := pageArg.toNat? | throw <| IO.userError "invalid page"
  let some denom := scaleArg.toNat? | throw <| IO.userError "invalid scale"
  if page == 0 || denom == 0 then throw <| IO.userError "page and scale must be positive"
  let password ← if opts.isEmpty then pure none else do
    -- readExact loops on short reads. Byte 33 detects excess without
    -- buffering an unbounded pipe or silently truncating the password.
    let pw ← readExact (← IO.getStdin) 33
    unless 1 ≤ pw.size && pw.size ≤ 32 && pw.data.all (fun c => 32 ≤ c && c ≤ 126) do
      throw <| IO.userError "invalid user password input"
    pure (some pw)
  let ceilings := LeanPdf.Shell.App.Budget.ceilings
  let client ← spawn worker {} #[] { noSubst := true, memLimitMiB := ceilings.workerMemMiB,
                                     cpuLimitS := ceilings.workerCpuS }
  try
    let bytes ← IO.FS.readBinFile pdf
    let req := match password with
      | none => Protocol.Request.openDoc bytes true
      | some pw => .openDocUser bytes pw
    let pages ← match ← client.request req (some 60000) with
      | .ok (.docInfo n repaired encrypted) =>
        if password.isSome && (n != 1 || repaired || !encrypted) then
          throw <| IO.userError "expected one encrypted page opened without repair"
        pure n
      | .ok (.error _ msg) => throw <| IO.userError msg
      | .error (.exited detail) => throw <| IO.userError s!"worker exited {← client.waitExit}: {detail}"
      | .error e => throw <| IO.userError (toString e)
      | _ => throw <| IO.userError "unexpected openDoc response"
    if page > pages then throw <| IO.userError s!"page {page} exceeds worker page count {pages}"
    match ← client.request (.render (page - 1) (1 / (denom : Rat)) 0 none) (some 120000) with
    | .ok (.image w h rgba complete) =>
      unless complete do throw <| IO.userError "page drawn partly: render work limit reached"
      unless w > 0 && h > 0 && rgba.size == w * h * 4 do
        throw <| IO.userError "invalid worker image dimensions or buffer"
      IO.FS.writeBinFile output rgba
      IO.println s!"{pages} {w} {h}"
    | .ok (.error _ msg) => throw <| IO.userError msg
    | .error (.exited detail) => throw <| IO.userError s!"worker exited {← client.waitExit}: {detail}"
    | .error e => throw <| IO.userError (toString e)
    | _ => throw <| IO.userError "unexpected render response"
  finally
    client.close
