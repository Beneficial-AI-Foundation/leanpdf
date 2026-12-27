import LeanGtk.Graphics.DisplayList

/-!
# The icons of the window (task 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The icons of the Tk viewer
(`::leanpdf::icon::…` in `App/Viewer.lean`; PDF.js's icons drawn anew, not copied) as shapes on the same
field of 32 × 32 pixels, by the same names, which `Toolbar.Button.icon`, `Sidebar.PanelInfo.icon` and
`Toolbar.ViewChoice.key` use.
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanGtk

/-- A stroke or a filled shape of an icon. -/
inductive Shape where
  /-- A line through these points. -/
  | line (width : Rat) (points : List (Rat × Rat))
  /-- The outline of a polygon. -/
  | ring (width : Rat) (points : List (Rat × Rat))
  /-- A filled polygon. -/
  | area (points : List (Rat × Rat))
  /-- The outline of a rectangle with round corners: left, top, right, bottom, radius. -/
  | frame (x0 y0 x1 y1 radius : Rat)
  /-- A filled circle. -/
  | dot (x y radius : Rat)

/-- The points as a path. -/
private def through (points : List (Rat × Rat)) : Path :=
  match points with
  | [] => .empty
  | (x, y) :: rest => rest.foldl (fun p (x, y) => p.lineTo ⟨x, y⟩) (Path.empty.moveTo ⟨x, y⟩)

/-- A shape in the colour `ink`, moved and enlarged by `m` and `k`. The path itself is transformed:
lean-gtk's painter evaluates a `DisplayList.transform` of anything but an image pixel by pixel, a second
for a tool bar (`LeanGtk/Tree/Fast/Spans.lean`, the last case of `run`). -/
def Shape.draw (m : Aff) (k : Rat) (ink : Rgba) (s : Shape) : DisplayList :=
  let pen (width : Rat) : StrokeStyle := { width := width * k, cap := .round, join := .round }
  match s with
  | .line w ps => .stroke ((through ps).transform m) (pen w) (.solid ink)
  | .ring w ps => .stroke ((through ps).close.transform m) (pen w) (.solid ink)
  | .area ps => .fill ((through ps).close.transform m) .nonzero (.solid ink)
  | .frame x0 y0 x1 y1 r =>
    .stroke ((Path.roundedRect x0 y0 (x1 - x0) (y1 - y0) r).transform m) (pen (3 / 2)) (.solid ink)
  | .dot x y r => .fill ((Path.circle x y r).transform m) .nonzero (.solid ink)

/-- The shapes of the icon `name`; an unknown name has none (`GuiTests/GuiChrome.lean` checks that every
name in use is here). -/
def icon (name : String) : List Shape :=
  match name with
  | "sidebar" => [.frame 8 9 24 23 2, .line (3 / 2) [(13, 9), (13, 23)]]
  | "up" => [.line (9 / 5) [(10, 19), (16, 13), (22, 19)]]
  | "down" => [.line (9 / 5) [(10, 13), (16, 19), (22, 13)]]
  | "minus" => [.line (9 / 5) [(10, 16), (22, 16)]]
  | "plus" => [.line (9 / 5) [(10, 16), (22, 16)], .line (9 / 5) [(16, 10), (16, 22)]]
  | "select" => [
      .line (3 / 2) [(25 / 2, 17 / 2), (29 / 2, 17 / 2), (16, 10), (35 / 2, 17 / 2), (39 / 2, 17 / 2)],
      .line (3 / 2) [(25 / 2, 47 / 2), (29 / 2, 47 / 2), (16, 22), (35 / 2, 47 / 2), (39 / 2, 47 / 2)],
      .line (3 / 2) [(16, 10), (16, 22)], .line (6 / 5) [(27 / 2, 16), (37 / 2, 16)]]
  | "highlight" => [.ring (3 / 2) [(19, 8), (24, 13), (15, 22), (10, 17)],
      .area [(10, 17), (15, 22), (12, 24), (8, 24), (8, 20)]]
  | "comment" => [.frame 8 8 24 20 3, .line (3 / 2) [(12, 20), (12, 25), (17, 20)],
      .line (6 / 5) [(12, 12), (20, 12)], .line (6 / 5) [(12, 31 / 2), (18, 31 / 2)]]
  | "trash" => [.line (3 / 2) [(19 / 2, 11), (45 / 2, 11)],
      .line (3 / 2) [(27 / 2, 11), (27 / 2, 17 / 2), (37 / 2, 17 / 2), (37 / 2, 11)],
      .line (3 / 2) [(11, 11), (12, 24), (20, 24), (21, 11)],
      .line (13 / 10) [(29 / 2, 29 / 2), (29 / 2, 41 / 2)], .line (13 / 10) [(35 / 2, 29 / 2), (35 / 2, 41 / 2)]]
  | "text" => [.line 2 [(9, 10), (23, 10)], .line 2 [(16, 10), (16, 23)]]
  | "draw" => [.ring (3 / 2) [(20, 8), (24, 12), (13, 23), (9, 23), (9, 19)],
      .line (3 / 2) [(18, 10), (22, 14)]]
  | "image" => [.frame 8 9 24 23 2, .line (3 / 2) [(9, 21), (14, 15), (18, 19), (20, 17), (23, 20)],
      .dot (39 / 2) 13 (3 / 2)]
  | "save" => [.line (8 / 5) [(16, 8), (16, 19)], .line (8 / 5) [(23 / 2, 29 / 2), (16, 19), (41 / 2, 29 / 2)],
      .line (8 / 5) [(9, 19), (9, 24), (23, 24), (23, 19)]]
  | "thumbs" => [.frame 11 7 21 (29 / 2) (3 / 2), .frame 11 (35 / 2) 21 25 (3 / 2)]
  | "outline" => [(8, 10), (11, 16), (11, 22)].flatMap fun (x, y) =>
      [.dot (x + 6 / 5) y (6 / 5), .line (3 / 2) [(x + 5, y), (24, y)]]
  | "attach" => [.line (3 / 2) [(20, 12), (27 / 2, 37 / 2), (27 / 2, 21), (31 / 2, 45 / 2), (35 / 2, 43 / 2),
      (23, 16), (47 / 2, 12), (21, 9), (18, 9), (21 / 2, 33 / 2), (10, 21)]]
  | "layers" => [.ring (3 / 2) [(16, 8), (24, 12), (16, 16), (8, 12)],
      .line (3 / 2) [(8, 16), (16, 20), (24, 16)], .line (3 / 2) [(8, 20), (16, 24), (24, 20)]]
  | "more" => [.line (8 / 5) [(10, 11), (15, 16), (10, 21)], .line (8 / 5) [(17, 11), (22, 16), (17, 21)]]
  | "single" => [.frame 11 8 21 24 0]
  | "vertical" => [.frame 11 6 21 14 0, .frame 11 18 21 26 0]
  | "two" => [.frame 7 9 15 23 0, .frame 17 9 25 23 0]
  | "two-scroll" => [.frame 8 6 15 14 0, .frame 17 6 24 14 0, .frame 8 18 15 26 0, .frame 17 18 24 26 0]
  | "chevron" => [.line (3 / 2) [(12, 14), (16, 18), (20, 14)]]
  | "check" => [.line 2 [(10, 16), (14, 20), (22, 12)]]
  | "open" => [.area [(11, 13), (21, 13), (16, 20)]]
  | "closed" => [.area [(13, 11), (20, 16), (13, 21)]]
  | "file" => [.ring (3 / 2) [(11, 8), (18, 8), (22, 12), (22, 24), (11, 24)],
      .line (3 / 2) [(18, 8), (18, 12), (22, 12)]]
  | "close" => [.line (8 / 5) [(11, 11), (21, 21)], .line (8 / 5) [(21, 11), (11, 21)]]
  | _ => []

/-- The icon `name` with the upper left corner of its field at device pixel (`x`, `y`); `k` device pixels
per pixel of the field. -/
def drawIcon (name : String) (x y k : Rat) (ink : Rgba) : DisplayList :=
  .container ((icon name).map (·.draw ⟨k, 0, 0, k, x, y⟩ k ink))

end LeanPdf.Shell.Gui.Chrome
