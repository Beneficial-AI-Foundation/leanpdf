import LeanPdf.Shell.Run.Display
import LeanGtk.Backend.X11.Startup

/-!
# The test program of the X11 backend (tasks 30.8, 30.7b)

Phase 30, Decision D30 of the ledger; `SRC/DOC/gtk-shell-design.md` §4.1. Test-only, never shipped:
`lake -R -Kgtk=true build display-probe`, then `DISPLAY=:N .lake/build/bin/display-probe` against an X
server (`Xvfb :N`; with `Xvfb :N -auth FILE` the server wants the cookie of FILE, and
`XAUTHORITY=FILE` tells the probe where it is). It is an `App` program run by `Run.run` with
`Run.Display.backend` in the lean-gtk configuration, so each step passes the monitor:

1. connect, the X11 setup exchange, a window that the server says is visible;
2. shared memory: a block handed to the server, filled, copied by the server into a pixmap, and read
   back through the connection;
   then the bell that ends a wait (`Backend.ring`): before, during and after the window;
3. what must be refused: a DISPLAY that names another machine, closed and unknown connections, sizes
   over the bounds.

Exit code 0: every line is `ok`. The packets are written by hand here, not with lean-gtk's encoders;
from lean-gtk come only the reading of DISPLAY and the setup request.
-/

namespace GuiTests.DisplayProbe

open LeanPdf.Shell LeanPdf.Shell.Effect

/-- One operation. -/
def perf {α : Type} (o : Op α) : App α := App.op o

/-- Ends the program with a message. -/
def fail {α : Type} (what : String) : App α := throw (IO.userError what)

/-- A line of output. -/
def say (line : String) : App Unit := perf (.writeStdout (line ++ "\n").toUTF8 true)

/-! ## Little-endian fields -/

/-- Two bytes. -/
def w16 (n : Nat) : ByteArray := ⟨#[n.toUInt8, (n / 256).toUInt8]⟩

/-- Four bytes. -/
def w32 (n : Nat) : ByteArray := w16 n ++ w16 (n / 65536)

/-- One byte of a packet; 0 beyond its end. -/
def r8 (b : ByteArray) (i : Nat) : Nat := ((b[i]?).getD 0).toNat

/-- Two bytes of a packet. -/
def r16 (b : ByteArray) (i : Nat) : Nat := r8 b i + 256 * r8 b (i + 1)

/-- Four bytes of a packet. -/
def r32 (b : ByteArray) (i : Nat) : Nat := r16 b i + 65536 * r16 b (i + 2)

/-- A request: operation, detail, the length in words, the rest. -/
def request (op detail : Nat) (body : ByteArray) : ByteArray :=
  ⟨#[op.toUInt8, detail.toUInt8]⟩ ++ w16 (1 + body.size / 4) ++ body

/-! ## Transfer -/

/-- The connection and the bytes read but not used yet. -/
structure Link where
  /-- The connection. -/
  id : DisplayId
  /-- Bytes not used yet. -/
  buffer : ByteArray := .empty

/-- Sends all bytes. -/
def Link.send (l : Link) (bytes : ByteArray) : App Unit := do
  let mut off := 0
  for _ in [0:100000] do
    if off ≥ bytes.size then return
    let n ← perf (.displayWrite l.id bytes off)
    off := off + n
    if n == 0 then
      let r ← perf (.displayWait l.id true (some 5000000000))
      unless r.writable || r.interrupted do fail "the server takes no bytes"
  fail "the write does not end"

/-- Reads until there are `n` bytes. -/
def Link.need (l : Link) (n : Nat) : App Link := do
  let mut buffer := l.buffer
  for _ in [0:100000] do
    if buffer.size ≥ n then return { l with buffer }
    let r ← perf (.displayWait l.id false (some 5000000000))
    unless r.readable || r.interrupted do fail "the server does not answer"
    if let some b ← perf (.displayRead l.id Run.Display.maxRead) then
      if b.isEmpty then fail "the server closed the connection"
      if b.size > Run.Display.maxChunk then fail "a read over the chunk size"
      buffer := buffer ++ b
  fail "the read does not end"

/-- The next reply. Events are left out, an X error ends the program. -/
def Link.reply (l : Link) : App (ByteArray × Link) := do
  let mut l := l
  for _ in [0:1000] do
    l ← l.need 32
    let kind := r8 l.buffer 0
    let size := 32 + if kind == 1 || kind == 35 then 4 * r32 l.buffer 4 else 0
    l ← l.need size
    let packet := l.buffer.extract 0 size
    l := { l with buffer := l.buffer.extract size l.buffer.size }
    if kind == 0 then fail s!"X error {r8 packet 1} for request {r8 packet 10}.{r16 packet 8}"
    if kind == 1 then return (packet, l)
  fail "no reply"

/-! ## The exchange -/

/-- Side of the test picture. -/
def side : Nat := 64

/-- The test picture: four bytes for each point, each different from its neighbours'. -/
def picture : ByteArray := Id.run do
  let mut b := ByteArray.empty
  for y in [0:side] do
    for x in [0:side] do
      b := b ++ ⟨#[(4 * x).toUInt8, (4 * y).toUInt8, (x + y).toUInt8, 0]⟩
  return b

/-- Setup with the credentials `a`, a window and a picture through shared memory. -/
def exchange (d : DisplayId) (a : Authority) : App Unit := do
  let setup ← match LeanGtk.X11.Wire.Setup.request .default a.name a.data with
    | .ok b => pure b
    | .error e => fail (toString e)
  let l : Link := { id := d }
  l.send setup
  let l ← l.need 8
  let size := 8 + 4 * r16 l.buffer 6
  let l ← l.need size
  let s := l.buffer.extract 0 size
  if r8 s 0 != 1 then fail "the server refused the setup (does it ask for a cookie?)"
  let base := r32 s 12
  let screen := 40 + (r16 s 24 + 3) / 4 * 4 + 8 * r8 s 29
  let root := r32 s screen
  let depth := r8 s (screen + 38)
  say s!"ok setup: root window {root}, depth {depth}"
  let l := { l with buffer := l.buffer.extract size l.buffer.size }
  let (window, gc, pixmap, block) := (base + 1, base + 2, base + 3, base + 4)
  -- CreateWindow, MapWindow, GetWindowAttributes
  l.send (request 1 0 (w32 window ++ w32 root ++ w16 10 ++ w16 10 ++ w16 200 ++ w16 100 ++ w16 0 ++
    w16 0 ++ w32 0 ++ w32 0))
  l.send (request 8 0 (w32 window) ++ request 3 0 (w32 window))
  let (r, l) ← l.reply
  if r8 r 26 != 2 then fail "the window is not visible"
  say "ok window: created, and the server says it is visible"
  -- QueryExtension, ShmQueryVersion
  l.send (request 98 0 (w16 7 ++ w16 0 ++ "MIT-SHM".toUTF8.push 0))
  let (r, l) ← l.reply
  if r8 r 8 != 1 then fail "the server has no MIT-SHM"
  let shm := r8 r 9
  l.send (request shm 0 .empty)
  let (r, l) ← l.reply
  if r16 r 8 != 1 || r16 r 10 < 2 then fail "MIT-SHM older than 1.2"
  -- ShmAttachFd, with the descriptor on its first byte
  let memory ← perf (.displayReserve (4 * side * side))
  let packet := request shm 6 (w32 block ++ w32 1)
  let sent ← perf (.displayAttach d memory packet)
  if sent == 0 then fail "the packet with the descriptor was not taken"
  l.send (packet.extract sent packet.size)
  perf (.displayFill memory 0 picture)
  -- CreatePixmap, CreateGC, ShmPutImage, GetImage
  l.send (request 53 depth (w32 pixmap ++ w32 root ++ w16 side ++ w16 side))
  l.send (request 55 0 (w32 gc ++ w32 pixmap ++ w32 0))
  l.send (request shm 3 (w32 pixmap ++ w32 gc ++ w16 side ++ w16 side ++ w16 0 ++ w16 0 ++ w16 side ++
    w16 side ++ w16 0 ++ w16 0 ++ ⟨#[depth.toUInt8, 2, 0, 0]⟩ ++ w32 block ++ w32 0))
  l.send (request 73 2 (w32 pixmap ++ w16 0 ++ w16 0 ++ w16 side ++ w16 side ++ w32 0x00ffffff))
  let (r, _) ← l.reply
  let back := r.extract 32 (32 + 4 * side * side)
  if back.data != picture.data then fail "the picture came back different"
  say s!"ok shared memory: {back.size} bytes filled, copied by the server and read back"

/-! ## What must be refused -/

/-- `p` must end with an error that contains `why`; 1 if it does not. -/
def refuses (what why : String) (p : App Unit) : App Nat := do
  let answer ← App.tryCatch (do p; pure none) fun e => pure (some (toString e))
  match answer with
  | some e =>
    if (e.splitOn why).length > 1 then
      say s!"ok refused, {what}: {e}"
      return 0
    say s!"FAIL {what}: {e}, expected: {why}"
    return 1
  | none =>
    say s!"FAIL {what}: not refused"
    return 1

/-- The negative cases; `n` is the display number. The number of failures. -/
def negatives (n : Nat) : App Nat := do
  let mut bad := 0
  for name in ["example.org:0", "192.0.2.1:0", "tcp/example.org:0", "/tmp/.X11-unix/X0", ":0/../x"] do
    bad := bad + (← refuses s!"DISPLAY={name}" "local DISPLAY" do
      match LeanGtk.X11.Startup.display name with
      | .ok (k, _) => discard <| perf (.displayConnect k)
      | .error e => fail (toString e))
  bad := bad + (← refuses "a display number over 32 bits" "no local display"
    (discard <| perf (.displayConnect 0x100000000)))
  let d ← perf (.displayConnect n)
  bad := bad + (← refuses "an oversized read" "more than 16777216"
    (discard <| perf (.displayRead d (Run.Display.maxRead + 1))))
  bad := bad + (← refuses "an empty read" "0 bytes" (discard <| perf (.displayRead d 0)))
  bad := bad + (← refuses "a write from beyond the end" "from 3 of 2"
    (discard <| perf (.displayWrite d "ab".toUTF8 3)))
  bad := bad + (← refuses "too long a wait" "longer"
    (discard <| perf (.displayWait d false (some (Run.Display.maxWaitNs + 1)))))
  bad := bad + (← refuses "too large a block" "not between"
    (discard <| perf (.displayReserve (Run.Display.maxBlock + 1))))
  bad := bad + (← refuses "an empty block" "not between" (discard <| perf (.displayReserve 0)))
  let m ← perf (.displayReserve 16)
  bad := bad + (← refuses "a fill over the end" "2 bytes at 15"
    (perf (.displayFill m 15 "ab".toUTF8)))
  bad := bad + (← refuses "an empty attach" "not between"
    (discard <| perf (.displayAttach d m .empty)))
  bad := bad + (← refuses "unknown shared memory" "not there"
    (perf (.displayFill ⟨m.id + 1⟩ 0 "a".toUTF8)))
  bad := bad + (← refuses "an unknown connection (by the monitor)" "not a display connection"
    (discard <| perf (.displayRead ⟨d.id + 1⟩ 1)))
  -- a closed connection, and its number after the next one was opened
  perf (.displayClose d)
  let e ← perf (.displayConnect n)
  if e == d then
    say "FAIL a number was given out twice"
    bad := bad + 1
  else say s!"ok a new number after a close: {d.id}, then {e.id}"
  for (what, p) in ([
      ("read", discard <| perf (.displayRead d 1)),
      ("write", discard <| perf (.displayWrite d "a".toUTF8 0)),
      ("wait", discard <| perf (.displayWait d false (some 0))),
      ("attach", discard <| perf (.displayAttach d m "a".toUTF8)),
      ("second close", perf (.displayClose d))] : List (String × App Unit)) do
    bad := bad + (← refuses s!"{what} on a closed connection" "is not open" p)
  -- the bounds of the tables
  for _ in [1:Run.Display.maxConnections] do discard <| perf (.displayConnect n)
  bad := bad + (← refuses "one connection too many" "open connections"
    (discard <| perf (.displayConnect n)))
  for _ in [0:Run.Display.maxBlocks] do discard <| perf (.displayReserve 16)
  bad := bad + (← refuses "the oldest block after too many" "not there"
    (perf (.displayFill m 0 "a".toUTF8)))
  return bad

/-- Resolves `n` promises: each rings once. -/
def rings (n : Nat) : App Unit := do
  for _ in [0:n] do
    let p ← perf (.newPromise (α := Unit))
    perf (.resolve p ())

/-- Waits at most so many milliseconds; whether a ring ended the wait, and after how long. -/
def waits (d : DisplayId) (ms : Nat) : App (Bool × Nat) := do
  let begin ← perf .monoNanos
  let r ← perf (.displayWait d false (some (ms * 1000000)))
  if r.readable || r.hangup || r.error then fail "a quiet connection is not quiet"
  return (r.interrupted, ((← perf .monoNanos) - begin) / 1000000)

/-- **The bell** (`Backend.ring`): a ring before a wait, during one, many at once. -/
def bell (d : DisplayId) : App Unit := do
  rings 1
  let (rung, ms) ← waits d 5000
  unless rung && ms < 1000 do fail s!"a ring before the wait: {rung}, {ms} ms"
  let (rung, ms) ← waits d 30
  if rung || ms < 29 then fail s!"one ring ended two waits: {rung}, {ms} ms"
  discard <| perf (.fork (dedicated := true) do perf (.sleep 100); rings 1)
  let (rung, ms) ← waits d 5000
  unless rung && 50 < ms && ms < 1000 do fail s!"a ring during the wait: {rung}, {ms} ms"
  rings 1000
  let (rung, _) ← waits d 5000
  let (again, _) ← waits d 30
  if !rung || again then fail s!"1000 rings, one wait: {rung}, {again}"
  -- More than the sockets hold: the ring does not block, and a few waits take them all.
  rings 10000
  let mut n := 0
  for _ in [0:100] do
    if (← waits d 10).1 then n := n + 1 else break
  unless 0 < n && n < 10 do fail s!"10000 rings ended {n} waits"
  say s!"ok bell: before and during a wait, 1000 rings end one wait, 10000 end {n}"

/-- The program. -/
def program : App UInt32 := do
  let name := (← perf (.getEnv .display)).getD ""
  let n ← match LeanGtk.X11.Startup.display name with
    | .ok (n, _) => pure n
    | .error e => fail (toString e)
  if (Run.Display.font 0).size < 1000 || !(Run.Display.font 255).isEmpty then
    fail "the linked fonts"
  say s!"ok font: {(Run.Display.font 0).size} bytes"
  let a ← perf (.startupAuthority n)
  say s!"ok authority: file {a.path}, a cookie of {a.data.size} bytes"
  -- Without a window a ring waits for the first wait, and there may be more than one wait takes.
  rings 10000
  let d ← perf (.displayConnect n)
  exchange d a
  let r ← perf (.displayWait d false (some 20000000))
  if r.readable || r.hangup || r.error then fail "a quiet connection is not quiet"
  say "ok wait: 20 ms without an event"
  bell d
  perf (.displayClose d)
  -- After the window: nobody waits, and nothing blocks.
  rings 10000
  say "ok bell: 10000 rings after the end"
  let bad ← negatives n
  say s!"display-probe: {if bad == 0 then "all ok" else s!"{bad} FAILED"}"
  return if bad == 0 then 0 else 1

end GuiTests.DisplayProbe

/-- Entry point of `display-probe`. -/
def main (args : List String) : IO UInt32 := do
  LeanPdf.Shell.Run.run (← LeanPdf.Shell.Run.Display.backend) { args, toolkit := .leanGtk }
    GuiTests.DisplayProbe.program
