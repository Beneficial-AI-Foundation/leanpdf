import LeanGtk.Style.Contrast

/-!
# The two sets of colours (task 30.44)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; `SRC/DOC/viewer-gtk-differences.md` §1.13. Pure. Everything that
the viewer draws around the pages has its colour from here, in a light and in a dark set. `Chrome.Part.dark` says which
one is shown (`State.colours` in `Chrome/Look.lean`). The light set has the colours of the Tk viewer (`::leanpdf::col`).

**What lies on the pages is the same in both**, because the pages stay as the document says: paper, selection, hits, the
frame of the selected mark, the box in which a text is typed. These colours are constants where they are drawn.

**Contrast.** `Colours.pairs` has every pair of a text, or of an icon, ring or border that carries a meaning, and what is
behind it. The guards at the end hold them against WCAG 2.2: 4.5 to 1 for text, 3 to 1 for the others, with lean-gtk's
calculation. That the list is complete for the texts and icons is checked in the sessions (`gui.look.dark/contrast`). The dark set
passes everywhere. The light set does not (`lightGaps`), and stays as it is: it is the Tk viewer's.
-/

namespace LeanPdf.Shell.Gui

open LeanGtk (Rgba ContrastUse)

/-- **One set of colours** for the window around the pages. -/
structure Colours where
  /-- Background of the bars and of the side bar. -/
  bar : Rgba
  /-- The line under a bar, and other lines that only divide. -/
  line : Rgba
  /-- Icons and labels. -/
  ink : Rgba
  /-- Icons and labels of what cannot be used now. -/
  inkOff : Rgba
  /-- A control under the pointer. -/
  hover : Rgba
  /-- A control that is pressed; the current page in the side bar. -/
  press : Rgba
  /-- A control that is on. -/
  on : Rgba
  /-- Separators, and the frames of the boxes of the tool bar. -/
  sep : Rgba
  /-- Panels, menus, tooltips, buttons with a frame. -/
  paper : Rgba
  /-- The edge of fields, menus and tooltips; the scroll position of a list. -/
  edge : Rgba
  /-- Text. -/
  text : Rgba
  /-- Less important text. -/
  dim : Rgba
  /-- The ring of the keyboard, and of the selected thumbnail. -/
  focus : Rgba
  /-- Background of a warning. -/
  warning : Rgba
  /-- Text of a warning. -/
  warningInk : Rgba
  /-- Background of the identity line. -/
  strip : Rgba
  /-- Text of the identity line. -/
  stripInk : Rgba
  /-- What a panel lies on: it darkens the window. -/
  shade : Rgba
  /-- A row of the side bar under the pointer. -/
  rowHover : Rgba
  /-- The row of the side bar that was chosen last. -/
  rowOn : Rgba
  /-- A layer that cannot be changed. -/
  locked : Rgba
  /-- The edge of a thumbnail. -/
  pageEdge : Rgba
  /-- The scroll position of the side bar. -/
  sideThumb : Rgba
  /-- A folder in the chooser. -/
  folder : Rgba
  /-- What is chosen in the panels of the marks. -/
  accent : Rgba
  /-- A switch that is off. -/
  off : Rgba
  /-- The edge of a colour field, and the dots for the thickness. -/
  swatchLine : Rgba
  /-- The line of a slider. -/
  track : Rgba
  /-- The part of it before the thumb. -/
  trackDone : Rgba
  /-- The thumb of a slider. -/
  knob : Rgba
  /-- Its edge. -/
  knobEdge : Rgba
  /-- The paper of a note that is read. -/
  note : Rgba
  /-- The paper of a note that is written. -/
  noteEdit : Rgba
  /-- The shadow of a note and of the bubble. -/
  shadow : Rgba
  /-- The icons of the bubble. -/
  bubbleInk : Rgba
  /-- The edge of the bubble and of its colour picker. -/
  bubbleEdge : Rgba
  /-- The lines between the buttons of the bubble. -/
  bubbleLine : Rgba
  /-- Around the pages. -/
  canvas : Rgba
  /-- The trough of a scrollbar of the pages. -/
  trough : Rgba
  /-- Its thumb. -/
  thumb : Rgba
  /-- The thumb while it is held. -/
  thumbHeld : Rgba
  deriving Repr

/-- **The light set**, that of the Tk viewer. -/
def Colours.light : Colours where
  bar := .ofRgb 0xf9 0xf9 0xfa
  line := .ofRgb 0xd7 0xd7 0xdb
  ink := .ofRgb 0x3b 0x3b 0x44
  inkOff := .ofRgb 0xb6 0xb6 0xbd
  hover := .ofRgb 0xe4 0xe4 0xe9
  press := .ofRgb 0xd2 0xd2 0xd9
  on := .ofRgb 0xdd 0xdd 0xe3
  sep := .ofRgb 0xd0 0xd0 0xd7
  paper := .ofRgb 0xff 0xff 0xff
  edge := .ofRgb 0x8f 0x8f 0x9d
  text := .ofRgb 0x15 0x14 0x1a
  dim := .ofRgb 0x5b 0x5b 0x66
  focus := .ofRgb 0x0a 0x84 0xff
  warning := .ofRgb 0xff 0xf1 0xc2
  warningInk := .ofRgb 0x47 0x2d 0x00
  strip := .ofRgb 0x15 0x14 0x1a
  stripInk := .ofRgb 0xff 0xff 0xff
  shade := .ofStraight ⟨0, 0, 0, 60⟩
  rowHover := .ofRgb 0xed 0xed 0xf1
  rowOn := .ofRgb 0xe0 0xe0 0xe6
  locked := .ofRgb 0x8f 0x8f 0x9d
  pageEdge := .ofRgb 0xc8 0xc8 0xd0
  sideThumb := .ofRgb 0xc8 0xc8 0xd0
  folder := .ofRgb 0x00 0x50 0xb0
  accent := .ofRgb 0x6b 0x45 0xd3
  off := .ofRgb 0x8f 0x8f 0x9d
  swatchLine := .ofRgb 0xb7 0xb7 0xc1
  track := .ofRgb 0xc6 0xc5 0xc7
  trackDone := .ofRgb 0xc1 0xb0 0xec
  knob := .ofRgb 0xc3 0xb5 0xee
  knobEdge := .ofRgb 0xb3 0xa3 0xe6
  note := .ofRgb 0xf7 0xf7 0xee
  noteEdit := .ofRgb 0xff 0xff 0xe8
  shadow := .ofRgb 0xe4 0xe4 0xe9
  bubbleInk := .ofRgb 0x6a 0x5b 0x92
  bubbleEdge := .ofRgb 0xd0 0xcf 0xd5
  bubbleLine := .ofRgb 0xe0 0xe0 0xe6
  canvas := .ofRgb 0xf0 0xf0 0xf4
  trough := .ofRgb 0xe4 0xe4 0xe9
  thumb := .ofRgb 0xa6 0xa6 0xb0
  thumbHeld := .ofRgb 0x7c 0x7c 0x88

/-- **The dark set.** -/
def Colours.dark : Colours where
  bar := .ofRgb 0x2b 0x2a 0x33
  line := .ofRgb 0x4a 0x49 0x55
  ink := .ofRgb 0xe3 0xe3 0xea
  inkOff := .ofRgb 0x78 0x77 0x83
  hover := .ofRgb 0x42 0x41 0x4d
  press := .ofRgb 0x50 0x4f 0x5b
  on := .ofRgb 0x49 0x48 0x54
  sep := .ofRgb 0x5b 0x5a 0x66
  paper := .ofRgb 0x1c 0x1b 0x22
  edge := .ofRgb 0x9a 0x9a 0xa7
  text := .ofRgb 0xfb 0xfb 0xfe
  dim := .ofRgb 0xc4 0xc4 0xce
  focus := .ofRgb 0x00 0xdd 0xff
  warning := .ofRgb 0x4d 0x3c 0x0a
  warningInk := .ofRgb 0xff 0xe8 0xa3
  strip := .ofRgb 0x00 0x00 0x00
  stripInk := .ofRgb 0xff 0xff 0xff
  shade := .ofStraight ⟨0, 0, 0, 130⟩
  rowHover := .ofRgb 0x39 0x38 0x43
  rowOn := .ofRgb 0x4a 0x49 0x55
  locked := .ofRgb 0xa6 0xa6 0xb1
  pageEdge := .ofRgb 0x5b 0x5a 0x66
  sideThumb := .ofRgb 0x8f 0x8f 0x9d
  folder := .ofRgb 0x9c 0xcb 0xff
  accent := .ofRgb 0xb8 0xa5 0xff
  off := .ofRgb 0x9a 0x9a 0xa7
  swatchLine := .ofRgb 0x8f 0x8f 0x9d
  track := .ofRgb 0x85 0x84 0x8f
  trackDone := .ofRgb 0xa0 0x8d 0xe0
  knob := .ofRgb 0xb3 0xa3 0xee
  knobEdge := .ofRgb 0xd2 0xc8 0xfa
  note := .ofRgb 0x2a 0x29 0x20
  noteEdit := .ofRgb 0x33 0x30 0x1d
  shadow := .ofRgb 0x0c 0x0c 0x10
  bubbleInk := .ofRgb 0xcb 0xbe 0xf2
  bubbleEdge := .ofRgb 0x5b 0x5a 0x66
  bubbleLine := .ofRgb 0x4a 0x49 0x55
  canvas := .ofRgb 0x16 0x15 0x1b
  trough := .ofRgb 0x2b 0x2a 0x33
  thumb := .ofRgb 0x8f 0x8f 0x9d
  thumbHeld := .ofRgb 0xc4 0xc4 0xce

/-- The set for a mode. -/
def Colours.of (dark : Bool) : Colours := if dark then .dark else .light

/-! ### Contrast -/

/-- What must stand out from what. -/
structure Colours.Pair where
  /-- The names of both. -/
  name : String
  /-- The text, icon, ring or border. -/
  front : Rgba
  /-- What is behind it or beside it. -/
  back : Rgba
  /-- Text, or something else that carries a meaning. -/
  use : ContrastUse := .text

/-- **Every pair that is used.** Left out are, as WCAG does, controls that cannot be used now (`inkOff`, `locked`) and lines
that only divide or decorate (`line`, `sep`, `pageEdge`, `bubbleEdge`, `bubbleLine`): nothing is lost with them. The background of lean-gtk's own fields is that of its
theme, also in high contrast. -/
def Colours.pairs (c : Colours) (dark : Bool) : List Colours.Pair :=
  let bars := [("bar", c.bar), ("hover", c.hover), ("press", c.press), ("on", c.on)]
  let papers := [("paper", c.paper), ("hover", c.hover), ("press", c.press), ("on", c.on)]
  let rows := [("bar", c.bar), ("rowHover", c.rowHover), ("rowOn", c.rowOn), ("press", c.press)]
  let fields := [false, true].map fun high => ("a field", (LeanGtk.Theme.select dark high).color .field)
  let all (name : String) (front : Rgba) (use : ContrastUse) (backs : List (String × Rgba)) : List Colours.Pair :=
    backs.map fun (b, back) => { name := s!"{name} on {b}", front, back, use }
  all "ink" c.ink .text (bars ++ papers.take 1 ++ [("rowHover", c.rowHover), ("rowOn", c.rowOn)]) ++
  all "text" c.text .text (bars ++ papers.take 1 ++ [("note", c.note), ("noteEdit", c.noteEdit)] ++ fields) ++
  all "dim" c.dim .text (rows ++ papers.take 2) ++
  all "folder" c.folder .text papers ++
  all "warningInk" c.warningInk .text [("warning", c.warning)] ++
  all "stripInk" c.stripInk .text [("strip", c.strip)] ++
  all "bubbleInk" c.bubbleInk .boundary (papers.take 3) ++
  all "focus" c.focus .boundary (bars ++ papers.take 1) ++
  all "edge" c.edge .boundary [("bar", c.bar), ("paper", c.paper)] ++
  all "sideThumb" c.sideThumb .boundary [("bar", c.bar)] ++
  all "thumb" c.thumb .boundary [("trough", c.trough)] ++
  all "thumbHeld" c.thumbHeld .boundary [("trough", c.trough)] ++
  [("accent", c.accent), ("off", c.off), ("swatchLine", c.swatchLine), ("track", c.track), ("trackDone", c.trackDone),
    ("knob", c.knob), ("knobEdge", c.knobEdge)].flatMap fun (name, front) => all name front .boundary (papers.take 1)

/-- The pairs that do not stand out enough. -/
def Colours.faint (dark : Bool) : List String :=
  (((Colours.of dark).pairs dark).filter fun p => !LeanGtk.WCAG.passes p.front p.back p.use).map (·.name)

/-- **Where the light set fails.** These are the Tk viewer's colours; another colour would change the picture in light mode. The
number of the page under the thumbnail of the current page has 4.46 to 1; the ring of the keyboard 2.4 to 2.9 to 1 against the
button inside it, but 3.4 to 1 against the bar around it; the others 1.6 to 2.3 to 1. -/
def Colours.lightGaps : List String :=
  ["dim on press", "focus on hover", "focus on press", "focus on on", "sideThumb on bar", "thumb on trough",
    "swatchLine on paper", "track on paper", "trackDone on paper", "knob on paper", "knobEdge on paper"]

-- **In the dark set everything stands out**, in the light set everything but these.
#guard Colours.faint true == []
#guard Colours.faint false == Colours.lightGaps

end LeanPdf.Shell.Gui
