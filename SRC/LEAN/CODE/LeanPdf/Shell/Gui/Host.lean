import LeanPdf.Shell.Effect
import LeanGtk.Backend.X11.Host

/-!
# lean-gtk's X11 host as an `App` program (task 30.9)

Phase 30, Decision D30 (1) of the ledger; `SRC/DOC/gtk-shell-design.md` §3, §4.1 and Appendix A.
lean-gtk's host loop is written for any monad `m : Type → Type` that offers its operations
(`XHost.Ops m`), but our effect layer `App` lives one universe higher. So the loop runs in a small
program tree (`Tree`) whose requests (`Req`) are first-order data, and `Host.toApp` turns each request
into the one operation of the monitor that it stands for. The toolkit thus reaches the display, the
clock and the random numbers only through `Op`s, each checked by the monitor.

The macOS host is in `HostMac.lean`, the Windows host in `HostWin.lean`.
-/

namespace LeanPdf.Shell.Gui.Host

open LeanPdf.Shell.Effect
open LeanGtk (Program Result LayoutFonts)

/-- One request of a lean-gtk host. `ε` are the program's own effects, `μ` its messages. -/
inductive Req (μ ε : Type) : Type where
  /-- Monotonic time in nanoseconds. -/
  | mono
  /-- Random bytes. -/
  | random (n : Nat)
  /-- The value of `DISPLAY`. -/
  | defaultDisplay
  /-- The credentials for the local display number `n`; only before `connect`. -/
  | authority (n : Nat)
  /-- Connect to the local display number `n`. -/
  | connect (n : Nat)
  /-- Read from the display. -/
  | read (d : DisplayId) (most : Nat)
  /-- Write to the display. -/
  | write (d : DisplayId) (b : ByteArray) (off : Nat)
  /-- Wait for the display. -/
  | wait (d : DisplayId) (w : Bool) (ns : Option Nat)
  /-- Close the connection. -/
  | close (d : DisplayId)
  /-- A block of shared memory. -/
  | reserve (n : Nat)
  /-- Copy bytes into a block. -/
  | fill (m : ShmId) (off : Nat) (b : ByteArray)
  /-- Send bytes with a block's descriptor. -/
  | attach (d : DisplayId) (m : ShmId) (b : ByteArray)
  /-- A call of the system's window (`HostMac.lean`, `HostWin.lean`). -/
  | window (c : WindowCall)
  /-- An effect of the program, answered at once. -/
  | effect (e : ε)
  /-- An effect of the program, which may be answered later. -/
  | defer (id : LeanGtk.EffectId) (e : ε)
  /-- One late answer (`Handlers.arrived`). -/
  | arrived
  /-- Has the task that stands for the message `m` ended (`Handlers.check`)? -/
  | check (m : μ)

/-- The answer to a request. `ρ` are the replies to the program's effects. -/
abbrev Req.Answer {μ ε : Type} (ρ : Type) : Req μ ε → Type
  | .mono => Nat
  | .random _ => ByteArray
  | .defaultDisplay => Option String
  | .authority _ => Authority
  | .connect _ => DisplayId
  | .read .. => Option ByteArray
  | .write .. => Nat
  | .wait .. => DisplayReady
  | .close _ => Unit
  | .reserve _ => ShmId
  | .fill .. => Unit
  | .attach .. => Nat
  | .window c => c.Result
  | .effect _ => Option ρ
  | .defer .. => LeanGtk.Backend.Jobs.Answer ρ
  | .arrived => Option (LeanGtk.EffectId × Option ρ)
  | .check _ => Option μ

/-- A program tree over `Req`. It is in `Type` because no constructor quantifies over a type. -/
inductive Tree (μ ε ρ α : Type) : Type where
  /-- The result. -/
  | pure (a : α)
  /-- A request and what follows its answer or its error. -/
  | ask (r : Req μ ε) (k : Except IO.Error (r.Answer ρ) → Tree μ ε ρ α)

variable {μ ε ρ : Type}

/-- Sequencing of trees. -/
def Tree.bind {α β : Type} : Tree μ ε ρ α → (α → Tree μ ε ρ β) → Tree μ ε ρ β
  | .pure a, f => f a
  | .ask r k, f => .ask r fun x => (k x).bind f

instance : Monad (Tree μ ε ρ) where
  pure := .pure
  bind := .bind

instance : MonadFinally (Tree μ ε ρ) where
  tryFinally' x f := do let a ← x; let b ← f (some a); return (a, b)

/-- The monad of the host loop: errors and the task registry `S` over the tree. -/
abbrev Host (μ ε ρ S : Type) := ExceptT IO.Error (StateT S (Tree μ ε ρ))

/-- What the application does for the loop. -/
structure Handlers (μ ε ρ : Type) where
  /-- Carries out an effect; it must not wait. -/
  effect : ε → App (Option ρ)
  /-- **The task route** (requirement G3 of `SRC/DOC/lean-gtk-requirements.md`). A task of the program
  is only the message that it stands for; it runs until this gives the message to deliver. lean-gtk
  asks every 2 ms while a task runs. By default a task ends at once with its own message. -/
  check : μ → App (Option μ) := fun m => pure (some m)
  /-- **Late answers** (requirement G3): for such an effect `none` of `effect` means "not yet", and the answer comes by
  `arrived`. What ends the wait of the window for it is `Run.Backend.ring`. -/
  late : ε → Bool := fun _ => false
  /-- Notes the number under which a late answer is awaited. -/
  park : LeanGtk.EffectId → App Unit := fun _ => pure ()
  /-- One late answer that is there, each once. Never waits. -/
  arrived : App (Option (LeanGtk.EffectId × Option ρ)) := pure none

/-- The one operation of the monitor that a request stands for, or what the handlers do. Every effect goes through
`Handlers.effect`. -/
def Req.perform (h : Handlers μ ε ρ) : (r : Req μ ε) → App (r.Answer ρ)
  | .mono => .op .monoNanos
  | .random n => .op (.randomBytes n)
  | .defaultDisplay => .op (.getEnv .display)
  | .authority n => .op (.startupAuthority n)
  | .connect n => .op (.displayConnect n)
  | .read d n => .op (.displayRead d n)
  | .write d b o => .op (.displayWrite d b o)
  | .wait d w ns => .op (.displayWait d w ns)
  | .close d => .op (.displayClose d)
  | .reserve n => .op (.displayReserve n)
  | .fill m o b => .op (.displayFill m o b)
  | .attach d m b => .op (.displayAttach d m b)
  | .window c => .op (.window c)
  | .effect e => h.effect e
  | .defer id e => do
    let r ← h.effect e
    if r.isNone && h.late e then
      h.park id
      return .later
    return .now r
  | .arrived => h.arrived
  | .check m => h.check m

/-- A tree as a program of the effect layer; an error of an operation goes to the loop. -/
def Tree.toApp (h : Handlers μ ε ρ) {α : Type} : Tree μ ε ρ α → App α
  | .pure a => .pure a
  | .ask r k =>
    .bind (.tryCatch (.bind (r.perform h) fun x => .pure (.ok x)) fun e => .pure (.error e))
      fun x => (k x).toApp h

/-- A computation of the loop, started with the registry `s`, as a program of the effect layer. -/
def Host.toApp {S : Type} (h : Handlers μ ε ρ) (s : S) {α : Type} (x : Host μ ε ρ S α) : App α :=
  .bind ((x.run.run s).toApp h) fun r => match r.1 with
    | .ok a => .pure a
    | .error e => .throw e

variable {S : Type}

/-- Issues one request. -/
def ask (r : Req μ ε) : Host μ ε ρ S (r.Answer ρ) :=
  fun s => Tree.ask r fun x => .pure (x, s)

/-- A result of lean-gtk; its error becomes ours. -/
def checked {α : Type} : Result α → Host μ ε ρ S α
  | .ok a => pure a
  | .error e => throw (.userError (toString e))

/-- Turns of a host loop before it gives up: 2⁶². -/
def turns : Nat := 4611686018427387904

/-- Repeats `step` until it gives a result, at most `turns` times. -/
def drive {α β : Type} (step : α → Host μ ε ρ S (Sum β α)) : Nat → α → Host μ ε ρ S β
  | 0, _ => throw (.userError "the window loop reached its turn limit")
  | n + 1, a => do
    match ← step a with
    | .inl b => return b
    | .inr a => drive step n a

/-- The readiness of a connection in lean-gtk's type. -/
def ready (r : DisplayReady) : LeanGtk.Driver.Posix.Ready :=
  ⟨r.readable, r.writable, r.hangup, r.error, r.interrupted⟩

/-- Effects and tasks. A task's handle is its message (`Handlers.check`). -/
def jobs : LeanGtk.Backend.Jobs.Ops (Host μ ε ρ S) μ ε ρ μ where
  effect e := ask (.effect e)
  launch job := pure (job ())
  check m := ask (.check m)
  cancel _ := pure ()
  defer := some fun id e => ask (.defer id e)
  arrived := some (ask .arrived)

/-- The registry of running tasks, kept for the cleanup. -/
abbrev Reg (μ ρ : Type) := LeanGtk.Driver.XHost.Registry μ ρ μ

open LeanGtk.Driver in
/-- Writes the request that makes the window the owner of the clipboard. lean-gtk may refuse it at its first byte, for
the time that the clock shows right before the write. Nothing is sent then. The rest of a request that has begun is
sent without a question. -/
def claim (d : DisplayId) (data : ByteArray) (offset : Nat) (permit : Nat → Bool) :
    Host μ ε ρ S (Posix.ClaimReport data offset permit) := do
  let send : Host μ ε ρ S {n : Nat // offset + n ≤ data.size} := do
    let n ← ask (.write d data offset)
    if fits : offset + n ≤ data.size then return ⟨n, fits⟩
    else throw (.userError "a display write passed its end")
  if start : offset = 0 then
    let t ← ask .mono
    if allowed : permit t = true then
      let n ← send
      return .sent ⟨n.val, some t, n.property, start, allowed⟩
    else return .refused t start (Bool.eq_false_iff.mpr allowed)
  else
    let n ← send
    return .sent ⟨n.val, none, n.property, Nat.pos_of_ne_zero start⟩

/-- What `claim` does for 4 bytes from `offset` on, if the clock shows 7 and the display takes `taken` bytes: whether it
wrote, and the count, or `none` for a refusal or an error. -/
private def claimed (offset taken : Nat) (allowed : Bool) : Bool × Option Nat :=
  let rec go {α : Type} (wrote : Bool) : Nat → Tree Unit Unit Unit α → Bool × Option α
    | 0, _ => (wrote, none)
    | _, .pure a => (wrote, some a)
    | n + 1, .ask .mono k => go wrote n (k (.ok 7))
    | n + 1, .ask (.write ..) k => go true n (k (.ok taken))
    | _, .ask .. => (wrote, none)
  let run := go false 9 ((claim (S := Unit) ⟨1⟩ ⟨#[1, 2, 3, 4]⟩ offset fun t => t == 7 && allowed).run.run ())
  (run.1, match run.2 with
    | some (.ok (.sent r), _) => some r.count
    | _ => none)

-- Allowed, refused, going on without a question, and a count beyond the end.
#guard claimed 0 3 true == (true, some 3) && claimed 0 3 false == (false, none) &&
  claimed 3 1 false == (true, some 1) && claimed 3 2 true == (true, none)

-- lean-gtk plans to read a cookie with the environment that `x11` gives.
#guard match LeanGtk.X11.Native.request .ordinary ":7" none { home := some "" } with
  | .ok r => r.plan.authority.map (·.number) == some 7 && r.plan.connect.number == 7
  | .error _ => false

open LeanGtk.Driver in
/-- lean-gtk's X11 operations on ours. There is no second connection (no desktop bus, no input
method). The cookie of the display comes from the user's X authority file, which the interpreter finds; a path of
lean-gtk's own configuration is not used. lean-gtk asks for a cookie only if it has the name of a file, so
`authorityEnvironment` gives it one. That name is never opened: of the plan, `credentials` uses only the number. -/
def x11 (fonts : LayoutFonts .default) :
    XHost.Ops (Host μ ε ρ (Reg μ ρ)) DisplayId μ ε ρ μ where
  checked := checked
  attempt x := tryCatch (Except.ok <$> x) fun e => return .error (.protocol "display" (toString e))
  defaultDisplay := return (← ask .defaultDisplay).getD ""
  authorityEnvironment := some (pure { home := some "" })
  credentials file := return (fun a => (a.name, a.data)) (← ask (.authority file.number))
  startupFonts _ := return fonts
  display to use := do
    let d ← ask (.connect to.number.toNat)
    tryFinally (use d) (ask (.close d))
  clock := ask .mono
  entropy := ask (.random 16)
  read d n := ask (.read d n)
  write d b o := ask (.write d b o)
  claimReport := claim
  checkedWrite _ _ _ _ := throw (.userError "no second connection")
  poll d w ms := return ready (← ask (.wait d w (ms.map (· * 1000000))))
  pair _ _ _ _ _ := throw (.userError "no second connection")
  wait d w ns := return ready (← ask (.wait d w ns))
  waitPair _ _ _ _ _ := throw (.userError "no second connection")
  close d := ask (.close d)
  peer _ use := use (.error (.unsupported "a second connection"))
  jobs := jobs
  -- What ends the wait early is reported as `interrupted`. A signal then counts as a ring, which costs one question.
  bell := some {
    wait := fun d w ns => do
      let r ← ask (.wait d w ns)
      return (ready r, r.interrupted)
    waitPair := fun _ _ _ _ _ => throw (.userError "no second connection") }
  get := getThe (Reg μ ρ)
  save := set
  drive a step := drive step turns a
  reserve := some fun n => do
    let m ← ask (.reserve n)
    return { fill := fun o b => ask (.fill m o b), attach := fun d b => ask (.attach d m b) }

/-- **The X11 host of the program `p`** as one program of the effect layer: it opens the window and
returns when the program ends. -/
def runX11 {σ : Type} (fonts : LayoutFonts .default) (h : Handlers μ ε ρ) (p : Program σ μ ε ρ)
    (cfg : LeanGtk.Driver.Config) : App LeanGtk.Driver.Stats :=
  Host.toApp h ({} : Reg μ ρ) do
    tryFinally (LeanGtk.Driver.XHost.connect (x11 fonts) p cfg .ordinary .display)
      (do (← getThe (Reg μ ρ)).cleanup (x11 (ε := ε) fonts).jobs)

end LeanPdf.Shell.Gui.Host
