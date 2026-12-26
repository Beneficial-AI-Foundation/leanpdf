import LeanPdf.Core.Parse
import LeanPdf.Core.Doc
import LeanPdf.Core.Raster.Region
import LeanPdf.Shell.Fonts

/-!
# Counted render work per page and per tile (tasks 13.4a, 29.5; calibration)

Read-only measuring tool for the render work allowance (`Limits.renderStepFactor`,
`Limits.renderStepFloor`; Plan.md §3 rule 2: resource limits). Driven by
`SRC/TOOLS/corpus/render-work.py`, which compiles this file and runs it once per PDF; the
numbers are in `SRC/DOC/render-work-calibration.md`.

`RenderWork FILE DPI [--tiles SIDE [--tile COL ROW]] [--page K] [--limits] [--check]` prints tab-separated lines:

    page  k  W  H  items  steps  over  check  ms
    tiles k  W  H  items  prepMs  paintMs  w,h,steps,over,ms;…
    images k  prepMs  units  refused

* `steps` is `RState.steps` of the final state of `Region.windowState`, the quantity the
  allowance is compared with: clip levels, fills, strokes, glyph masks, compositing, images,
  shadings, tiling cells, Type 3 glyphs. Without `--limits` nothing stops (the floor of the
  allowance is `Clip.noLimit`), so the numbers are the work the page or tile needs; with
  `--limits` the shipped allowance applies and `over` is 1 when it was spent.
* The page line is the whole-page window at DPI. With `--tiles SIDE` the page is prepared once
  and cut into the viewers' grid (`App.View.tilesFor`: squares of SIDE pixels anchored at the
  page's corner, the last column and row clipped) over the uncropped page box, and there is no
  page line. `--tile COL ROW` measures that one tile of every page.
* The images line (task 29.21) has the units of image work that the page's preparation spent
  (`Image.Purse.used`), the quantity `Limits.maxImageWork` bounds, and how many images were refused.
  Without `--limits` none is.
* `--page K` measures page K only.
* `--check` compares the page image with `Glyph.renderDocPage`'s (1 equal, 0 not, `-` not asked).
* Times are wall-clock milliseconds, for the hostile inputs only: they depend on the load.
-/

open LeanPdf LeanPdf.Core LeanPdf.Core.Raster
open LeanPdf.Core.Raster.Region

/-- Steps, stop flag and buffer size of one window (the size forces the render). -/
@[noinline] def runWindow (pp : PreparedPage) (x y w h : Nat) : IO (Nat × Bool × Nat) := do
  let t0 ← IO.monoMsNow
  let s := windowState pp x y w h
  let r := (s.rs.steps, s.exceeded)
  if s.rs.buf.size != 4 * w * h then throw (IO.userError "buffer size")
  let t1 ← IO.monoMsNow
  return (r.1, r.2, t1 - t0)

def main (args : List String) : IO UInt32 := do
  let path :: dpiS :: rest := args
    | IO.eprintln "usage: RenderWork FILE DPI [--tiles SIDE [--tile COL ROW]] [--page K] [--limits] [--check]"; return 2
  let some dpi := dpiS.toNat? | IO.eprintln "bad dpi"; return 2
  let side := match rest.dropWhile (· != "--tiles") with
    | _ :: s :: _ => s.toNat?.getD 0
    | _ => 0
  let only : Option (Nat × Nat) := match rest.dropWhile (· != "--tile") with
    | _ :: c :: r :: _ => some (c.toNat?.getD 0, r.toNat?.getD 0)
    | _ => none
  let onlyPage := match rest.dropWhile (· != "--page") with
    | _ :: k :: _ => k.toNat?.getD 0
    | _ => 0
  let check := rest.contains "--check"
  let limits : Limits := if rest.contains "--limits" then {} else { maxImageWork := Clip.noLimit }
  let bytes ← IO.FS.readBinFile path
  let doc ← match parseWith limits bytes with
    | .error e => IO.println s!"#open-error\t{repr e}"; return 1
    | .ok d => match (Doc.ofSession d.session limits).1 with
      | .error e => IO.println s!"#open-error\t{repr e}"; return 1
      | .ok doc => pure doc
  let subst ← LeanPdf.Shell.Fonts.loadSubstFonts limits
  let zoom : Rat := (dpi : Rat) / 72
  let base : Fill.Config := Fill.Config.ofLimits limits
  let cfg := if rest.contains "--limits" then base else { base with renderStepFloor := Clip.noLimit }
  IO.println s!"#pages\t{doc.pages.size}"
  let out ← IO.getStdout
  for k in [0:doc.pages.size] do
   if onlyPage != 0 && onlyPage != k + 1 then continue
   if let some page := doc.pages[k]? then
    let t0 ← IO.monoMsNow
    match (prepareDocPage limits doc page zoom .r0 (Filter.Budget.init limits) cfg subst).1 with
    | .error e => IO.println s!"error\t{k + 1}\t{(toString (repr e)).replace "\n" " "}"
    | .ok pp =>
      let n := pp.items.size
      let imgs := pp.fonts.images
      let refused := fun (s : Image.Slot) => match s with | .refused => 1 | _ => 0
      let nref := imgs.xobjs.fold (fun n _ s => n + refused s) 0 +
        imgs.inlines.fold (fun n _ es => es.foldl (fun n e => n + refused e.slot) n) 0
      let used := imgs.purse.used
      if used + nref > Clip.noLimit then throw (IO.userError "image work")
      let t1 ← IO.monoMsNow
      IO.println s!"images\t{k + 1}\t{t1 - t0}\t{used}\t{nref}"
      if side == 0 then
        let (W, H) := pp.pageSize
        let (steps, over, ms) ← runWindow pp 0 0 W H
        let ok := if check then
            match (Glyph.renderDocPage limits doc page zoom .r0 (Filter.Budget.init limits) cfg subst).1 with
            | .ok im => if im.data == (windowState pp 0 0 W H).rs.buf then "1" else "0"
            | .error _ => "0"
          else "-"
        IO.println s!"page\t{k + 1}\t{W}\t{H}\t{n}\t{steps}\t{if over then 1 else 0}\t{ok}\t{ms}"
      else
        let (W, H) := pp.fullSize
        let mut cells : Array String := #[]
        let mut total := 0
        for r in [0:(H + side - 1) / side] do
          for c in [0:(W + side - 1) / side] do
           if only.isNone || only == some (c, r) then
            let w := min side (W - c * side)
            let h := min side (H - r * side)
            let (steps, over, ms) ← runWindow pp (c * side) (r * side) w h
            total := total + ms
            cells := cells.push s!"{w},{h},{steps},{if over then 1 else 0},{ms}"
        IO.println s!"tiles\t{k + 1}\t{W}\t{H}\t{n}\t{t1 - t0}\t{total}\t{";".intercalate cells.toList}"
      out.flush
  return 0
