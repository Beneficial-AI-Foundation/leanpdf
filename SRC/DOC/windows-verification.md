# Windows verification on a machine (Phase 21)

What was checked by hand on a Windows machine, as opposed to GitHub's Windows runner (ledger
Phase 21, milestone M21). The machine: Windows 11 Pro Insider Preview, build 26300 (26H2),
**ARM64**, a QEMU virtual machine, 4 cores, 8 GB RAM. The x86_64 build runs there under x64
emulation. The viewer was the staged build in `C:\safepdf-tools\stage\bin`. It was built on
2026-12-15 from branch `phase-20-windows-port` at `a010dc4`, plus the uncommitted 21.5b change
(the worker under x64 emulation, ledger Decisions 2026-12-15 (21.5b)).

## Interactive viewer check (row 21.2b), 2026-12-15

The human ran the check on 2026-12-15 and reported, in their words: "I ran the manual tests and
everything looks good". The lines below carry that one summary; no defect was reported for any
of them. The report did not name the files used or whether pages rendered in the viewer's own
process (`SAFEPDF_VIEWER_WORKER=0`) or through the confined worker, which started on this machine
the same day (row 21.5b). The one file the human named earlier,
`Frege - The Thought a Logical Inquiry.pdf` (a JSTOR scan), shows gray placeholders for its page
scans: they are JBIG2 images, which SafePDF does not decode, by design (Plan.md §2), so this is
not a defect.

| Check | How | Result (ok / defect) | Notes |
|---|---|---|---|
| Open a file | Ctrl+O, or the path on the command line | ok | the human's summary |
| Scroll through it | wheel, scroll bar | ok | the human's summary |
| Zoom in, out and fit | toolbar and keys | ok | the human's summary |
| Select text and copy it into Notepad | drag, Ctrl+C, paste | ok | the human's summary |
| Search a word | Ctrl+F | ok | the human's summary |
| Outline panel | click an entry | ok | the human's summary |
| A link (its address is shown, never opened) | click a link | ok | the human's summary |
| Thumbnails | sidebar | ok | the human's summary |
| Highlight | annotation tool | ok | the human's summary |
| Note | annotation tool | ok | the human's summary |
| Free text | annotation tool | ok | the human's summary |
| Ink | annotation tool | ok | the human's summary |
| Save to a new file and reopen it | Save As, then open | ok | the human's summary |
| XFDF export and import | menu | ok | the human's summary |
| Display scale 100 % | Settings, Display, Scale | ok | the human's summary |
| Display scale 150 % | Settings, Display, Scale | ok | the human's summary |
| Keyboard: Ctrl+O, Ctrl+S, Ctrl+F, Ctrl+plus, Ctrl+minus, F9, Page Down | keys | ok | the human's summary |
