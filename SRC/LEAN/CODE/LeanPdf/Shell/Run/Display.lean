import LeanPdf.Shell.Run
import LeanPdf.Shell.Run.Date
import LeanPdf.Shell.Run.FileMode
import LeanPdf.Shell.Run.Opener
import Std.Internal.UV.System
import Std.Sync.Mutex

/-!
# The X11 backend of the interpreter (tasks 30.8, 30.7b)

Phase 30, Decision D30 (2) of the ledger; `SRC/DOC/gtk-shell-design.md` §2, §4.1.

An interpreter module (`LeanPdf.Shell.Run.*`, where the capability scan allows raw IO): the display
fields of `Run.Backend` for the lean-gtk viewer on Linux. The C under it is lean-gtk's
`c/lgtk_posix.c` (one local socket), `c/lgtk_shm.c` (memory shared with the display server) and
`c/lgtk_assets.c` (the bundled fonts), linked from its package.

* **Own `@[extern]`s, no import of lean-gtk.** lean-gtk's bindings of these C functions are private,
  its `Driver.Posix` imports sound modules, and the capability scan refuses a lean-gtk module that
  reaches a foreign function (D30 (2), (6)). So this module declares the same C symbols itself, and
  `SRC/LEAN/TOOLS/capscan.lean` compares each type with lean-gtk's own declaration.
  The module builds without the option `gtk`; only linking a program needs lean-gtk's objects.
* **Local only.** `connect n` opens `/tmp/.X11-unix/Xn` and nothing else: a number is all it takes, and
  the C function knows no other address family than `AF_UNIX`.
* **Bounded.** `maxRead`, `maxChunk`, `maxPacket`, `maxWaitNs`, `maxConnections`, `maxBlock`,
  `maxShared`, `maxBlocks`. What is over a bound is refused with an error that says so.
* **Identifiers are used once.** The monitor keeps a connection in its list after `displayClose`, so
  this module has its own table (`Table`): a number is given out once in a run, and a closed or unknown
  one is refused.
* **Old blocks go.** No operation releases a block of shared memory (lean-gtk drops its last reference
  instead, which an identifier does not have). The least recently used blocks beyond the bounds are
  released here. A later use of one is an error, for which lean-gtk's host sends the picture through the
  connection instead.
* **The clock** needs no field: `Op.monoNanos` is `IO.monoNanosNow`, the monotonic clock that the wait
  counts on too.
* **The cookie** (`Op.startupAuthority`) comes from the file that `XAUTHORITY` names, or else from
  `.Xauthority` in the home folder, as in Xlib. Only a `MIT-MAGIC-COOKIE-1` entry for the local display
  is taken. Where there is no such file or no such entry the viewer connects without a cookie, also as
  in Xlib: a server that wants one then refuses the connection and says so.
* **Files and links** (task 30.14b). `writable` and `copyMode` are `Run/FileMode.lean`, `openUri` is
  `Run/Opener.lean`: what the Tk viewer has from Tcl and its shim.
* **The date** (`Op.currentDate`, task 30.47) is `Run/Date.lean`.
-/

namespace LeanPdf.Shell.Run.Display

open LeanPdf.Shell.Effect

/-- A block of shared memory of the C side; its last reference closes it. -/
opaque Segment : Type

@[extern "lgtk_connect"] private opaque openFd (name : @& ByteArray) : IO UInt32
@[extern "lgtk_pair"] private opaque openPair : IO (UInt32 × UInt32)
@[extern "lgtk_close"] private opaque closeFd (fd : UInt32) : IO Unit
@[extern "lgtk_recv"] private opaque recv (fd count : UInt32) : IO (Option ByteArray)
@[extern "lgtk_send"] private opaque send (fd : UInt32) (data : @& ByteArray) (off : USize) : IO Nat
@[extern "lgtk_wait"] private opaque waitFd (a b : UInt32) (wa wb : Bool) (ns : UInt64) : IO UInt16
@[extern "lgtk_shm_create"] private opaque openSegment (size : UInt32) : IO Segment
@[extern "lgtk_shm_write"] private opaque fillSegment (s : @& Segment) (offset : UInt32)
  (data : @& ByteArray) : IO Unit
@[extern "lgtk_shm_send"] private opaque sendSegment (s : @& Segment) (socket : UInt32)
  (packet : @& ByteArray) : IO Nat
@[extern "lgtk_font_bytes"] private opaque linkedFont (index : UInt8) : ByteArray

/-! ## Bounds -/

/-- The most a program may ask for in one read: 16 MiB, lean-gtk's limit of one reply
(`Limits.displayReply`). -/
def maxRead : Nat := 16777216

/-- The most one read returns, whatever was asked: 64 KiB. -/
def maxChunk : Nat := 65536

/-- The largest buffer that a write or an attach may be given. -/
def maxPacket : Nat := 0x7fffffff

/-- The longest finite wait: 2³¹ - 1 ms, the C side's limit. -/
def maxWaitNs : Nat := 0x7fffffff * 1000000

/-- The most connections open at one time. The viewer has one. -/
def maxConnections : Nat := 4

/-- The largest block of shared memory: 256 MiB, a picture of 8192 by 8192 pixels. -/
def maxBlock : Nat := 268435456

/-- The most shared memory at one time: 512 MiB, enough for the three blocks of a window of 7680 by
4320 pixels. -/
def maxShared : Nat := 536870912

/-- The most blocks at one time. -/
def maxBlocks : Nat := 32

/-- The largest X authority file that is read: 1 MiB, thousands of displays. -/
def maxAuthority : Nat := 1048576

/-! ## The tables -/

/-- Things under numbers that are given out once: `next` only grows. -/
structure Table (α : Type) where
  /-- The next number. -/
  next : Nat := 0
  /-- What is open, the most recently used first. -/
  live : List (Nat × α) := []

/-- Adds `a` under a new number. -/
def Table.add {α : Type} (t : Table α) (a : α) : Nat × Table α :=
  (t.next, { next := t.next + 1, live := (t.next, a) :: t.live })

/-- What is open under `id`; it becomes the most recently used. -/
def Table.use {α : Type} (t : Table α) (id : Nat) : Option α × Table α :=
  match t.live.lookup id with
  | some a => (some a, { t with live := (id, a) :: t.live.filter (·.1 != id) })
  | none => (none, t)

/-- Takes `id` out; its number does not come back. -/
def Table.take {α : Type} (t : Table α) (id : Nat) : Option α × Table α :=
  (t.live.lookup id, { t with live := t.live.filter (·.1 != id) })

#guard
  let (a, t) := ({} : Table String).add "a"
  let (b, t) := t.add "b"
  let (gone, t) := t.take a
  let (c, t) := t.add "c"
  a == 0 && b == 1 && c == 2 && gone == some "a" && (t.use a).1 == none && (t.take a).1 == none &&
    (t.use b).1 == some "b" && (t.use b).2.live.map (·.1) == [1, 2] && (t.use 9).1 == none

/-- The entries to keep, the most recently used first: the first one always, then while there are at
most `count` of them with at most `bytes` bytes together. -/
def keep {α : Type} (size : α → Nat) (count bytes : Nat) : List (Nat × α) → List (Nat × α)
  | [] => []
  | x :: rest => x :: go (count - 1) (bytes - size x.2) rest
where
  /-- The rest of the list, within what is left of the bounds. -/
  go (count bytes : Nat) : List (Nat × α) → List (Nat × α)
    | [] => []
    | x :: rest =>
      if count == 0 || size x.2 > bytes then [] else x :: go (count - 1) (bytes - size x.2) rest

#guard (keep id 3 10 [(5, 4), (4, 4), (3, 2), (2, 0)]).map (·.1) == [5, 4, 3] &&
  (keep id 3 10 [(5, 4), (4, 7), (3, 1)]).map (·.1) == [5] &&
  (keep id 3 10 [(5, 20), (4, 1)]).map (·.1) == [5]

/-- An open connection. The lock is held during every call, so the descriptor cannot be closed, and its
number given to another file, while a call uses it. A wait without limit therefore holds up a close from
another task. -/
structure Connection where
  /-- The descriptor. -/
  fd : UInt32
  /-- Whether it is closed. -/
  closed : Std.Mutex Bool

/-- A block of shared memory and its size. -/
structure Block where
  /-- The memory. -/
  segment : Segment
  /-- Its size in bytes. -/
  size : Nat

/-- What the backend holds during a run. -/
structure State where
  /-- The connections. -/
  connections : IO.Ref (Table Connection)
  /-- The shared memory. -/
  blocks : IO.Ref (Table Block)
  /-- The bell: two connected sockets inside this process, which its children do not get. A byte written to `bell`
  makes `ear` readable, and so ends a wait. They stay open until the process ends, so that a late ring never meets a
  number that was given to another file. -/
  bell : UInt32
  /-- The end of the bell that a wait listens to. -/
  ear : UInt32

/-! ## The X authority file -/

/-- One entry of an X authority file. -/
structure Entry where
  /-- The kind of address: 256 is this computer, 65535 any. -/
  family : Nat
  /-- The address; for family 256 the host name. -/
  address : ByteArray
  /-- The display number in decimal digits; empty: every display. -/
  number : ByteArray
  /-- The name of the authorization protocol. -/
  name : ByteArray
  /-- The cookie. -/
  data : ByteArray

/-- The 16-bit number at `i`, the high byte first. -/
def beWord (b : ByteArray) (i : Nat) : Option Nat := do
  return (← b[i]?).toNat * 256 + (← b[i + 1]?).toNat

/-- The field at `i`, its length first, and the place after it. -/
def authorityField (b : ByteArray) (i : Nat) : Option (ByteArray × Nat) := do
  let n ← beWord b i
  if i + 2 + n ≤ b.size then some (b.extract (i + 2) (i + 2 + n), i + 2 + n) else none

/-- The entry at `i` and the place after it. -/
def authorityEntry (b : ByteArray) (i : Nat) : Option (Entry × Nat) := do
  let family ← beWord b i
  let (address, i) ← authorityField b (i + 2)
  let (number, i) ← authorityField b i
  let (name, i) ← authorityField b i
  let (data, i) ← authorityField b i
  return ({ family, address, number, name, data }, i)

/-- The entries of the file from `i` on, at most `fuel`; those before the first one that is cut off. An
entry has at least 10 bytes. -/
def authorityEntries (b : ByteArray) : (fuel : Nat) → (i : Nat) → List Entry
  | 0, _ => []
  | fuel + 1, i => match authorityEntry b i with
    | some (e, next) => e :: authorityEntries b fuel next
    | none => []

/-- The one protocol that is used. -/
def cookieName : ByteArray := "MIT-MAGIC-COOKIE-1".toUTF8

/-- The cookie for display `n` of the computer `host`: the first entry for this computer, or else the
first one for any. -/
def cookieFor (n : Nat) (host : String) (file : ByteArray) : Option ByteArray :=
  let fits := (authorityEntries file (file.size / 10 + 1) 0).filter fun e =>
    e.name == cookieName && e.data.size == 16 && (e.number.isEmpty || e.number == (toString n).toUTF8)
  let own := fits.find? fun e => e.family == 256 && e.address == host.toUTF8
  (own <|> fits.find? (·.family == 65535)).map (·.data)

/-- An entry as bytes, for the checks below. -/
private def entryBytes (family : Nat) (parts : List ByteArray) : ByteArray :=
  let word (n : Nat) : ByteArray := ⟨#[(n / 256).toUInt8, n.toUInt8]⟩
  parts.foldl (fun b p => b ++ word p.size ++ p) (word family)

#guard
  let cookie (x : UInt8) : ByteArray := ⟨Array.replicate 16 x⟩
  let entry (family : Nat) (host number : String) (x : UInt8) :=
    entryBytes family [host.toUTF8, number.toUTF8, cookieName, cookie x]
  let file := entry 65535 "" "" 1 ++ entry 256 "other" "7" 2 ++ entry 256 "me" "7" 3 ++
    entry 256 "me" "8" 4 ++ entry 0 "me" "9" 5
  let first (n : Nat) (host : String) (file : ByteArray) := (cookieFor n host file).bind (·[0]?)
  first 7 "me" file == some 3 && first 8 "me" file == some 4 && first 7 "other" file == some 2 &&
    first 9 "me" file == some 1 && first 8 "other" (entry 256 "me" "8" 4) == none &&
    -- cut off in the last entry: the ones before it count; nothing at all in an empty file
    first 7 "me" (file.extract 0 (file.size - 1)) == some 3 && first 7 "me" (file.extract 0 9) == none &&
    first 7 "me" .empty == none &&
    -- another protocol, a cookie of another length
    first 7 "me" (entryBytes 65535 [.empty, .empty, "XDM-AUTHORIZATION-1".toUTF8, cookie 1]) == none &&
    first 7 "me" (entryBytes 65535 [.empty, .empty, cookieName, ⟨#[1]⟩]) == none

/-- `Op.startupAuthority`: the cookie for the local display `n`. An error while reading counts as no
file. The path is in the result whenever the file could be read, also when nothing in it fits. -/
def authority (n : Nat) : IO Authority := do
  let anonymous : Authority := { path := none, name := .empty, data := .empty }
  let path ← match ← IO.getEnv "XAUTHORITY" with
    | some p => pure p
    | none => match ← IO.getEnv "HOME" with
      | some home => pure (home ++ "/.Xauthority")
      | none => return anonymous
  let content ← try some <$> Shell.Read.readFile path maxAuthority catch _ => pure none
  match content with
  | none => return anonymous
  | some (.error _) => return { anonymous with path := some path }
  | some (.ok file) =>
    let host ← try Std.Internal.UV.System.osGetHostname catch _ => pure ""
    match cookieFor n host file with
    | some data => return { path := some path, name := cookieName, data }
    | none => return { anonymous with path := some path }

/-! ## The operations -/

/-- The error of a refused argument. -/
def refused (what : String) : IO.Error := .userError s!"display: {what}"

/-- The socket of the local display number `n`, as the C side wants it: with its final zero. -/
def socketPath (n : Nat) : Option ByteArray :=
  if n ≤ 0xffffffff then some (s!"/tmp/.X11-unix/X{n}".toUTF8.push 0) else none

#guard (socketPath 7).map (·.data) == some ("/tmp/.X11-unix/X7".toUTF8.push 0).data &&
  (socketPath 0x100000000).isNone

/-- Runs `f` on the open connection `d`, under its lock. -/
def State.withFd {α : Type} (s : State) (d : DisplayId) (f : UInt32 → IO α) : IO α := do
  let some c := (← s.connections.get).live.lookup d.id
    | throw (refused s!"connection {d.id} is not open")
  c.closed.atomically do
    if ← get then throw (refused s!"connection {d.id} is not open")
    f c.fd

/-- Runs `f` on the block `m`. -/
def State.withBlock {α : Type} (s : State) (m : ShmId) (f : Block → IO α) : IO α := do
  let some b ← s.blocks.modifyGet (·.use m.id)
    | throw (refused s!"shared memory {m.id} is not there")
  f b

/-- `Op.displayConnect`: the local socket of display `n`, never another machine. -/
def State.connect (s : State) (n : Nat) : IO DisplayId := do
  let some path := socketPath n | throw (refused s!"no local display has the number {n}")
  let closed ← Std.Mutex.new false
  let fd ← openFd path
  -- Counted when it is added: two tasks may connect at the same time.
  let added ← s.connections.modifyGet fun t =>
    if t.live.length ≥ maxConnections then (none, t)
    else let (id, t) := t.add { fd, closed }; (some id, t)
  let some id := added
    | closeFd fd; throw (refused s!"more than {maxConnections} open connections")
  return ⟨id⟩

/-- `Op.displayRead`: at most `most` bytes, and never more than `maxChunk`. -/
def State.read (s : State) (d : DisplayId) (most : Nat) : IO (Option ByteArray) := do
  if most == 0 then throw (refused "a read of 0 bytes")
  if most > maxRead then throw (refused s!"a read of {most} bytes, more than {maxRead}")
  s.withFd d fun fd => recv fd (min most maxChunk).toUInt32

/-- `Op.displayWrite`: the bytes from `offset` on; 0: try again. -/
def State.write (s : State) (d : DisplayId) (bytes : ByteArray) (offset : Nat) : IO Nat := do
  if bytes.size > maxPacket then
    throw (refused s!"a write of {bytes.size} bytes, more than {maxPacket}")
  if offset > bytes.size then throw (refused s!"a write from {offset} of {bytes.size} bytes")
  s.withFd d fun fd => send fd bytes offset.toUSize

/-- `Backend.ring`: ends the present or the next wait. Never blocks. If the sockets are full, no byte is taken, and
then enough rings are waiting. -/
def State.ring (s : State) : IO Unit := discard (send s.bell (ByteArray.empty.push 1) 0)

/-- The most rings that one wait takes. More are left for the next one. -/
def maxRings : UInt32 := 4096

/-- `Op.displayWait`. It does not end early without a reason; a signal and a ring are reported as `interrupted`. The
rings so far are taken before it returns, so many of them end one wait. -/
def State.wait (s : State) (d : DisplayId) (writable : Bool) (ns : Option Nat) :
    IO DisplayReady := do
  if ns.any (· > maxWaitNs) then throw (refused s!"a wait longer than {maxWaitNs} ns")
  -- All ones: no limit.
  let limit := (ns.map Nat.toUInt64).getD 0xffffffffffffffff
  let flags ← s.withFd d fun fd => waitFd fd s.ear writable false limit
  let bit (mask : UInt16) := flags &&& mask != 0
  -- The ear's bits are eight places higher.
  let rung := bit 0x100
  if rung then discard (recv s.ear maxRings)
  return { readable := bit 1, writable := bit 2, hangup := bit 4, error := bit 8,
           interrupted := bit 16 || rung }

/-- `Op.displayClose`. The connection is out of the table even if the system reports an error. -/
def State.close (s : State) (d : DisplayId) : IO Unit := do
  let some c ← s.connections.modifyGet (·.take d.id)
    | throw (refused s!"connection {d.id} is not open")
  c.closed.atomically do
    set true
    closeFd c.fd

/-- `Op.displayReserve`. It releases the least recently used blocks beyond the bounds. -/
def State.reserve (s : State) (size : Nat) : IO ShmId := do
  if size == 0 || size > maxBlock then
    throw (refused s!"shared memory of {size} bytes, not between 1 and {maxBlock}")
  let segment ← openSegment size.toUInt32
  return ⟨← s.blocks.modifyGet fun t =>
    let (id, t) := t.add { segment, size }
    (id, { t with live := keep Block.size maxBlocks maxShared t.live })⟩

/-- `Op.displayFill`: all bytes, or an error and none. -/
def State.fill (s : State) (m : ShmId) (offset : Nat) (bytes : ByteArray) : IO Unit :=
  s.withBlock m fun b => do
    if offset + bytes.size > b.size then
      throw (refused s!"{bytes.size} bytes at {offset} of shared memory of {b.size} bytes")
    fillSegment b.segment offset.toUInt32 bytes

/-- `Op.displayAttach`: the packet, with the block's descriptor on its first byte; 0: try again. -/
def State.attach (s : State) (d : DisplayId) (m : ShmId) (packet : ByteArray) : IO Nat :=
  s.withBlock m fun b => do
    if packet.isEmpty || packet.size > maxPacket then
      throw (refused s!"a packet of {packet.size} bytes, not between 1 and {maxPacket}")
    s.withFd d fun fd => sendSegment b.segment fd packet

/-- **The X11 backend** of one run: `base` with the display fields, the rights of files and the opener
of web addresses filled in, and empty tables. -/
def backend (base : Backend := .default) : IO Backend := do
  let (bell, ear) ← openPair
  let s : State := { connections := ← IO.mkRef {}, blocks := ← IO.mkRef {}, bell, ear }
  return { base with
    startupAuthority := authority
    openUri := Opener.openWith Opener.systemOpener
    writable := FileMode.writable, copyMode := FileMode.copyMode, currentDate := Date.current
    displayConnect := s.connect, displayRead := s.read, displayWrite := s.write
    displayWait := s.wait, ring := s.ring, displayClose := s.close, displayReserve := s.reserve
    displayFill := s.fill, displayAttach := s.attach }

/-- The bytes of a font linked into the program, by its place in lean-gtk's list (`FontAsset`); empty
beyond its end. Each call copies the font. The viewer's root hands it to the program:
`bundledFonts fun f => Display.font f.ctorIdx.toUInt8`. -/
def font (index : UInt8) : ByteArray := linkedFont index

end LeanPdf.Shell.Run.Display
