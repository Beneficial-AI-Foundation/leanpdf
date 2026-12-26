import LeanPdf.Shell.App.Smoke.Panels

/-!
# Viewer smoke driver: deep zoom with tiles (task 16.12, issue #38)

Plan.md §6 Phase 16 "Deep zoom" (ledger Decisions 16.8): the smoke case `deepzoom` of
`SRC/TOOLS/viewer-smoke.sh` (`LEANPDF_VIEWER_SMOKE_MODE=deepzoom`). At 400–800 % a page whose
whole image would exceed `Budget.Ceilings.pagePixels` is drawn as tile photos; this driver
checks that the visible tiles are at full resolution — each tile's image equals the core's
region render of its window (`Core.Raster.Region.renderRegion`), and each tile photo holds
exactly that image with the page's highlights multiplied in at the tile's offset
(`Marks.compositeAt`) — that scrolling brings new tiles and drops those that left, that a view
across two tiled pages keeps both pages' tiles within the photo pool, and that going back to
100 % leaves no tile behind. The case `stopped` (task 29.6) checks what the viewer says of pages
and tiles whose render work allowance is spent. Test-only code (raw `IO`, like the other smoke drivers; only
`viewer-test` imports it).
-/

namespace LeanPdf.Shell.App.Viewer.Smoke

open LeanPdf.Shell
open LeanPdf.Core.Doc (Doc)
open LeanPdf.Core.Raster (Clip.Image)
open LeanPdf.Core.Raster.Geom (Pt Box rotAdd toPage toScreen)

/-- The value of one hex digit (ASCII byte), 0 for anything else. -/
def hexDigit (b : UInt8) : Nat :=
  let n := b.toNat
  if 48 ≤ n && n ≤ 57 then n - 48
  else if 97 ≤ n && n ≤ 102 then n - 87
  else if 65 ≤ n && n ≤ 70 then n - 55
  else 0

/-- The pixels of Tk photo `name` as RGB bytes, row by row (`NAME data`: a list of rows of
`#rrggbb` colours). -/
def photoRgb (name : String) : IO ByteArray := do
  let bs := (← run [name, "data"]).toUTF8
  let mut out := ByteArray.emptyWithCapacity (bs.size / 8 * 3)
  let byte (i : Nat) : UInt8 := (bs[i]?).getD 0
  let mut i := 0
  for _ in [0:bs.size] do
    if i + 6 ≥ bs.size then break
    if byte i == 35 then
      for k in [0:3] do
        out := out.push (UInt8.ofNat (16 * hexDigit (byte (i + 1 + 2 * k)) +
          hexDigit (byte (i + 2 + 2 * k))))
      i := i + 7
    else i := i + 1
  return out

/-- The RGB bytes of an RGBA buffer (alpha dropped). -/
def rgbOf (rgba : ByteArray) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity (rgba.size / 4 * 3)
  for i in [0:rgba.size / 4] do
    for k in [0:3] do
      out := out.push ((rgba[4 * i + k]?).getD 0)
  return out

/-- The canvas coordinates of the first item with tag `tag` (`.c coords`), rounded. -/
def itemXY (tag : String) : IO (Option (Int × Int)) := do
  let cs := ((← run [".c", "coords", tag]).splitOn " ").filter (!·.isEmpty)
  match cs with
  | [x, y] => return do
      let x ← View.parseDecimal x
      let y ← View.parseDecimal y
      return (x.floor, y.floor)
  | _ => return none

/-- Names of the live Tk photos of tiles (`::leanpdf::tP_C_R`). -/
def tilePhotoNames : IO (List String) := do
  let names := ((← run ["image", "names"]).splitOn " ").filter (!·.isEmpty)
  return names.filter fun n =>
    n.startsWith "::leanpdf::t" && ((n.drop 12).toString.toList.head?.any Char.isDigit)

/-- **One report of the tiles of the current view** (`TAG-…: value` lines): the status line,
whether the current page is tiled, its zoom and image size; the tiles the view keeps, shown,
visible, missing, and the visible tiles `View.viewVisible` expects; canvas items and photos of
tiles; tiles not at full resolution (photo size ≠ tile size, item not at the tile's place);
for up to `check` visible tiles of the current page: those whose image differs from the core's
region render of their window (`prepareDocPage` once, `renderRegion` per tile), whose photo
differs from that image with the highlights multiplied in at the tile's offset
(`Marks.compositeAt`), and those a highlight changed; the photo pool and `photoMismatch`. -/
def tileReport (st : IO.Ref State) (tag : String) (check : Nat := 12) : IO (Array String) := do
  discard <| run ["update"]
  let s ← st.get
  let mut out : Array String := #[]
  let some doc ← smokeDoc st | return #[s!"{tag}-error: no document"]
  let some sl := slotOf s s.page | return #[s!"{tag}-error: no slot"]
  out := out.push s!"{tag}-status: {← run [".status", "cget", "-text"]}"
  out := out.push s!"{tag}-page: {s.page + 1}"
  out := out.push s!"{tag}-tiled: {sl.vp.tiled}"
  out := out.push s!"{tag}-zoom-pct: {View.zoomPct sl.vp.zoom s.scaling}"
  out := out.push s!"{tag}-image-px: {sl.place.w * sl.place.h}"
  out := out.push s!"{tag}-page-pixels: {Budget.ceilings.pagePixels}"
  out := out.push s!"{tag}-has-photo: {s.hasPhoto s.page}"
  let okTiles := s.tiles.filter (·.res.toBool)
  out := out.push s!"{tag}-tiles: {okTiles.size}"
  out := out.push s!"{tag}-tiles-err: {s.tiles.size - okTiles.size}"
  out := out.push s!"{tag}-visible: {(okTiles.filter (·.visible)).size}"
  out := out.push s!"{tag}-want: {s.tileWant.length}"
  out := out.push s!"{tag}-missing: {(s.tilesMissing false).length}"
  out := out.push s!"{tag}-tile-pages: {",".intercalate ((tilePages s).map (toString ∘ (· + 1)))}"
  let expected ← match ← viewBand s with
    | some band => pure (View.viewVisible (tiledInView s band)).length
    | none => pure 0
  out := out.push s!"{tag}-visible-expected: {expected}"
  out := out.push s!"{tag}-items: {← tagCount "tile"}"
  out := out.push s!"{tag}-photos: {(← tilePhotoNames).length}"
  -- Full resolution: one photo pixel per canvas pixel, at the tile's place in the page.
  let mut fullBad := 0
  for ts in okTiles do
    let w := (← run ["image", "width", tilePhoto ts.key]).toNat?.getD 0
    let h := (← run ["image", "height", tilePhoto ts.key]).toNat?.getD 0
    let some tsl := slotOf s ts.key.key.page | fullBad := fullBad + 1; continue
    let xy ← itemXY (tileTag ts.key)
    let want : Int × Int := ((tsl.place.x + ts.tile.x : Nat), (tsl.place.y + ts.tile.y : Nat))
    if w != ts.tile.w || h != ts.tile.h || xy != some want then fullBad := fullBad + 1
  out := out.push s!"{tag}-fullres-bad: {fullBad}"
  -- Sharp: the tile is the region render of its window; the photo is that image with the
  -- page's highlights multiplied in at the tile's offset.
  let d := match s.preview.map (LeanPdf.Api.openBytes · { limits }) with
    | some (.ok d) => d.doc
    | _ => doc
  let mine := (okTiles.filter fun ts => ts.visible && ts.key.key.page == s.page).toList.take check
  let mut regionBad := 0
  let mut photoBad := 0
  let mut marked := 0
  let mut checked := 0
  if let some page := d.pages[s.page]? then
    let t0 ← IO.monoNanosNow
    let (pp, _) := LeanPdf.Core.Raster.Region.prepareDocPage limits d page sl.vp.zoom s.rot
      (LeanPdf.Core.Filter.Budget.init limits) (subst := s.subst) (oc := s.oc)
    match pp with
    | .error e => out := out.push s!"{tag}-prepare-error: {renderError e}"
    | .ok pp =>
      let t1 ← IO.monoNanosNow
      out := out.push s!"{tag}-prepare-ms: {formatMs (t1 - t0)}"
      for ts in mine do
        let .ok img := ts.res | continue
        checked := checked + 1
        match LeanPdf.Core.Raster.Region.renderRegion pp ts.tile.x ts.tile.y ts.tile.w ts.tile.h with
        | .ok r => if r.w != img.w || r.h != img.h || r.data != img.data then regionBad := regionBad + 1
        | .error _ => regionBad := regionBad + 1
        let comp := Marks.compositeAt sl.vp.zoom sl.vp.rot sl.vp.box ts.tile.x ts.tile.y img.w img.h
          img.data (drawnMarks s s.page)
        if comp != img.data then marked := marked + 1
        if (← photoRgb (tilePhoto ts.key)) != rgbOf comp then photoBad := photoBad + 1
  out := out.push s!"{tag}-checked: {checked}"
  out := out.push s!"{tag}-region-bad: {regionBad}"
  out := out.push s!"{tag}-photo-bad: {photoBad}"
  out := out.push s!"{tag}-marked: {marked}"
  let tileBytes := okTiles.foldl (fun a ts => a + Budget.photoBytes ts.tile.w ts.tile.h) 0
  out := out.push s!"{tag}-tile-bytes: {tileBytes}"
  out := out.push s!"{tag}-room: {s.photoPool.ceiling - Budget.ceilings.thumbReserve}"
  out := out.push s!"{tag}-photo-used: {s.photoPool.used}"
  out := out.push s!"{tag}-photo-ceiling: {s.photoPool.ceiling}"
  out := out.push s!"{tag}-mismatch: {← photoMismatch st}"
  return out

/-- Scrolls the main canvas so that its view's top is scroll-region pixel `top`, then lets
the viewer follow (`viewChanged`). -/
def scrollTop (st : IO.Ref State) (top : Nat) : IO Unit := do
  let s ← st.get
  discard <| run [".c", "yview", "moveto", fmtFracFine ((top : Rat) / ((max s.regionH 1 : Nat) : Rat))]
  viewChanged st

/-- **The deep zoom smoke steps** (task 16.12, `LEANPDF_VIEWER_SMOKE_MODE=deepzoom`, run in
Vertical Scrolling on the two-page fixture and on a corpus paper): a highlight on page 1; 800 %
(time to sharp: the zoom command waits for the view's tiles in smoke mode) with the highlight's
corner scrolled to the view's corner — `tileReport` `z800`; a scroll by one and a half views
(tiles that came and went, `scroll`); a burst of six scrolls without waiting (renders
cancelled), then everything settled (no tile render left, the work pool empty); a view across
the boundary of pages 1 and 2 (`two`: both pages' tiles, within the room); page 2 at 800 %
(`rot`: `/Rotate 90` on the fixture); 600 % (`z600`); back to 100 % (`z100`: no tile, item or
tile photo left, the page photo back). Writes `deepzoom.txt`. -/
def smokeDeepZoom (st : IO.Ref State) (dir : String) : IO Unit := do
  let mut out : Array String := #[]
  settle st
  let s ← st.get
  let some doc := s.doc | throw (IO.userError "no document")
  let some pg0 := doc.pages[0]? | throw (IO.userError "no page")
  let bx := pg0.box
  let w := bx.urx - bx.llx
  let h := bx.ury - bx.lly
  -- A highlight across the upper left part of page 1 (several tiles wide at 800 %).
  let q : Box := ⟨bx.llx + w * 12 / 100, bx.ury - h * 16 / 100, bx.llx + w * 45 / 100,
    bx.ury - h * 12 / 100⟩
  if let some (m, _) := s.marks.addHighlight 0 .yellow [q] then
    st.modify ({ · with marks := m })
    marksChanged st
  repaint st
  out := out.push s!"pages: {doc.pages.size}"
  out := out.push s!"pool-before: {(← st.get).photoPool.used}"
  let (_, hwm0) ← memKiB
  -- 800 %: in smoke mode the zoom waits for the tiles of its view.
  let t0 ← IO.monoNanosNow
  zoomChoose st "800"
  let t1 ← IO.monoNanosNow
  out := out.push s!"time-to-sharp-ms: {formatMs (t1 - t0)}"
  out := out.push s!"first-tiles-put: {(← st.get).tilesPut}"
  out := out.push s!"first-tile-renders: {(← st.get).tileRenders}"
  -- The highlight's corner at the view's corner.
  showAt st 0 (.dest (some (q.llx - 6)) (some (q.ury + 6)))
  settle st
  out := out ++ (← tileReport st "z800")
  -- Scrolling by one and a half views: new tiles come, those out of band and ring go.
  let keys1 := (← st.get).tiles.toList.map (·.key)
  let put1 := (← st.get).tilesPut
  if let some (top, bot, _, _) ← viewBand (← st.get) then
    scrollTop st (top + 3 * (bot - top) / 2)
  settle st
  let keys2 := (← st.get).tiles.toList.map (·.key)
  out := out.push s!"scroll-new: {(keys2.filter (!keys1.contains ·)).length}"
  out := out.push s!"scroll-gone: {(keys1.filter (!keys2.contains ·)).length}"
  out := out.push s!"scroll-put: {(← st.get).tilesPut - put1}"
  out := out ++ (← tileReport st "scroll" 4)
  -- A burst of scrolls without waiting: the renders the view left are cancelled.
  let c0 := (← st.get).tilesCancelled
  for k in [0:6] do
    if let some (top, bot, _, _) ← viewBand (← st.get) then
      scrollTop st (top + (bot - top) * (if k % 2 == 0 then 2 else 1))
  settle st
  sweepSide st
  let s ← st.get
  out := out.push s!"burst-cancelled: {s.tilesCancelled - c0}"
  out := out.push s!"burst-tile-jobs-end: {s.tileJobs.size}"
  out := out.push s!"burst-pool-used-end: {s.pool.used - (s.textJobs ++ s.linkJobs).foldl (fun a j => a + (j.ticket.map (·.bytes)).getD 0) 0}"
  out := out ++ (← tileReport st "burst" 4)
  -- A view across the boundary of pages 1 and 2.
  if let (some sl0, some (top, bot, _, _)) := (slotOf s 0, ← viewBand s) then
    let mid := sl0.place.y + sl0.place.h
    scrollTop st (mid - min mid ((bot - top) / 2))
  settle st
  out := out ++ (← tileReport st "two" 4)
  -- Page 2 (the fixture's `/Rotate 90`).
  if doc.pages.size > 1 then
    goTo st 1
    settle st
    out := out ++ (← tileReport st "rot" 8)
  -- 600 %.
  zoomChoose st "600"
  settle st
  out := out ++ (← tileReport st "z600" 4)
  -- Back to 100 %: no tile left, the page photo back.
  zoomChoose st "100"
  settle st
  out := out ++ (← tileReport st "z100" 0)
  let s ← st.get
  let (rss, hwm) ← memKiB
  out := out.push s!"tiles-put: {s.tilesPut}"
  out := out.push s!"tile-renders: {s.tileRenders}"
  out := out.push s!"tile-render-ms: {formatMs s.tileNs}"
  out := out.push s!"tiles-cancelled: {s.tilesCancelled}"
  out := out.push s!"photo-peak: {s.photoPeak}"
  out := out.push s!"photo-refused: {s.photoRefused}"
  out := out.push s!"cache-bytes: {s.cache.bytes}"
  out := out.push s!"cache-budget: {s.cache.budget}"
  out := out.push s!"worker: {s.worker.isSome}"
  out := out.push s!"worker-renders: {s.workerRenders}"
  if let some ses := s.worker then
    let ws ← ses.state.get
    out := out.push s!"worker-spawns: {ws.spawns}"
    out := out.push s!"worker-kills: {ws.kills}"
    out := out.push s!"worker-timeouts: {ws.timeouts}"
  out := out.push s!"rss-kib: {rss}"
  out := out.push s!"hwm-kib: {hwm}"
  out := out.push s!"hwm0-kib: {hwm0}"
  out := out.push "done"
  IO.FS.writeFile ((dir : System.FilePath) / "deepzoom.txt") ("\n".intercalate out.toList ++ "\n")
  discard <| run ["destroy", "."]

/-- **What the viewer says of drawings that stopped** (task 29.6): `TAG-…: value` lines — the status
line; the texts of the notes on the canvas (`ppart`); the current page's visible tiles, how many of
them were drawn partly and how many of those carry a note; the renders so far. -/
def stoppedReport (st : IO.Ref State) (tag : String) : IO (Array String) := do
  discard <| run ["update"]
  let s ← st.get
  let mut out : Array String := #[]
  out := out.push s!"{tag}-status: {← run [".status", "cget", "-text"]}"
  out := out.push s!"{tag}-page: {s.page + 1}"
  out := out.push s!"{tag}-tiled: {s.isTiled s.page}"
  let texts (tag : String) : IO (List String) := do
    let ids := ((← run [".c", "find", "withtag", tag]).splitOn " ").filter (!·.isEmpty)
    let mut ts : List String := []
    for id in ids do
      if (← run [".c", "type", id]) == "text" then ts := (← run [".c", "itemcget", id, "-text"]) :: ts
    return ts
  out := out.push s!"{tag}-notes: {" | ".intercalate (← texts "ppart")}"
  out := out.push s!"{tag}-page-note: {" | ".intercalate (← texts s!"ppart&&e{s.page}")}"
  let shown := s.tiles.toList.filter fun t => t.visible && t.key.key.page == s.page && t.res.toBool
  let part := shown.filter fun t => s.partialKeys.contains t.key.render
  out := out.push s!"{tag}-tiles: {shown.length}"
  out := out.push s!"{tag}-tiles-err: {(s.tiles.filter (!·.res.toBool)).size}"
  out := out.push s!"{tag}-partial: {part.length}"
  let mut noted := 0
  for t in part do
    if (← texts s!"ppart&&{tileTag t.key}") == [partialText] then noted := noted + 1
  out := out.push s!"{tag}-noted: {noted}"
  out := out.push s!"{tag}-renders: {s.workerRenders + s.tileRenders}"
  return out

/-- **The smoke steps for drawings that stop at their render work allowance** (task 29.6,
`LEANPDF_VIEWER_SMOKE_MODE=stopped`, on `viewer-smoke-pdf.py --stopped`): page 1 at 100 % is drawn
partly (`p1`); page 2 is complete (`p2`); back on page 1 nothing is rendered again (`back`); page 2
at 800 % has stopped tiles along its top beside complete ones (`top`); scrolled away
from them the message goes (`away`), and back it returns without a new render (`again`). Writes
`stopped.txt`. -/
def smokeStopped (st : IO.Ref State) (dir : String) : IO Unit := do
  let mut out : Array String := #[]
  let go (p : Nat) : IO Unit := do goTo st p; settle st
  zoomChoose st "100"
  settle st
  go 1; go 0
  out := out ++ (← stoppedReport st "p1")
  go 1
  out := out ++ (← stoppedReport st "p2")
  go 0
  out := out ++ (← stoppedReport st "back")
  go 1
  zoomChoose st "800"
  settle st
  let s ← st.get
  let some pg := s.doc.bind (·.pages[1]?) | throw (IO.userError "no page 2")
  let bx := pg.box
  let top : IO Unit := do showAt st 1 (.dest (some bx.llx) (some bx.ury)); settle st
  let away : IO Unit := do
    showAt st 1 (.dest (some bx.llx) (some ((bx.lly + bx.ury) / 2))); settle st
  top; away; top
  out := out ++ (← stoppedReport st "top")
  away
  out := out ++ (← stoppedReport st "away")
  top
  out := out ++ (← stoppedReport st "again")
  out := out.push s!"worker: {(← st.get).worker.isSome}"
  out := out.push "done"
  IO.FS.writeFile ((dir : System.FilePath) / "stopped.txt") ("\n".intercalate out.toList ++ "\n")
  discard <| run ["destroy", "."]

end LeanPdf.Shell.App.Viewer.Smoke
