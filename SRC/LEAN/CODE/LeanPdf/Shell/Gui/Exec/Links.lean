import LeanPdf.Shell.Gui.Exec.Files

/-!
# Carrying out `Fx.link` (tasks 30.10b, 30.12, 30.14b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. The effect comes only from the user's yes
(`Overlay.answered`), so it tells the monitor and opens **one** address once: a confirmation serves for one opening
(`Event.urisAfter`). The system's opener may take up to a second to say that it failed, so it runs in a task.
-/

namespace LeanPdf.Shell.Gui.Exec

open LeanPdf.Shell.Effect

/-- Hands an address to the web browser. -/
def link (d : Desk) (f : LinkFx) : App (Option Reply) := do
  match f with
  | .openUri address =>
    discard <| tell (.link address)
    let t ← App.asTask (dedicated := true) <| Reply.link address <$>
      App.tryCatch (App.perform (.openUri address)) fun e => return .error (toString e)
    App.modifyRef d.links (· ++ [t])
    return none
  | .collect =>
    match ← App.getRef d.links with
    | [] => return none
    | t :: rest =>
      if !(← App.hasFinished t) then return none
      App.setRef d.links rest
      match ← App.wait t with
      | .ok r => return some r
      | .error e => return some (.link "" (.error (toString e)))

end LeanPdf.Shell.Gui.Exec
