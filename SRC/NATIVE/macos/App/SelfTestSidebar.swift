// SelfTestSidebar.swift — the self-test's checks of task 11.3d2 (the sidebar and the honest UI):
// thumbnails (count, sizes, lazy rendering at the thumbnail priority, the current-page highlight
// following the view, a click's jump in the history), the outline (rows, the jump target), the
// attachments (listed without decoding, bytes saved to a file, refused targets), the layers
// (a toggle changes the layers state and re-renders the pages and thumbnails; radio groups and
// locked groups), the page mode's panel, and the identity line of a full-screen state (the strip,
// without entering real full screen), and the page area beside the sidebar (task 28.10: the clip
// view with an inset, and the document window's real split view). Plan.md §6 Phase 11; SRC/DOC/macos-design.md §1–§3. Headless
// like SelfTest.swift; the attachment and optional-content fixtures are generated into the
// output directory as the Tk smoke cases 1v and 1w generate theirs (no golden has either).

import AppKit
import LeanPdfC

extension SelfTest {
    /// A PDF from its objects (object number -> body), with an xref table and `/Root 1 0 R`.
    static func pdfData(_ objs: [Int: String]) -> Data {
        let n = (objs.keys.max() ?? 0) + 1
        var body = Data("%PDF-1.7\n".utf8)
        var offs: [Int: Int] = [:]
        for k in objs.keys.sorted() {
            offs[k] = body.count
            body.append(Data("\(k) 0 obj\n".utf8))
            body.append(objs[k].map { Data($0.utf8) } ?? Data())
            body.append(Data("\nendobj\n".utf8))
        }
        let x = body.count
        var tail = "xref\n0 \(n)\n0000000000 65535 f \n"
        for k in 1..<n {
            tail += offs[k].map { String(format: "%010d 00000 n \n", $0) } ?? "0000000000 65535 f \n"
        }
        tail += "trailer\n<< /Size \(n) /Root 1 0 R >>\nstartxref\n\(x)\n%%EOF\n"
        body.append(Data(tail.utf8))
        return body
    }

    static let hello = "Hello from an attachment.\n"
    static let dataBin = String(repeating: "0123456789abcdef", count: 64)

    /// att.pdf (the Tk smoke case 1v's shape): `/PageMode /UseAttachments`, an outline, a name
    /// tree with hello.txt (/Desc, /Params /Size, text/plain), data.bin (filtered with
    /// /ASCIIHexDecode instead of Tk's /FlateDecode, so its size is known only once decoded) and
    /// an external file specification, two pages; page 2 has a file attachment annotation
    /// (icon.txt) at [400 600 430 640] (task 11.3f).
    static func attachmentsPDF() -> Data {
        func stream(_ d: String, _ s: String) -> String { "<< \(d) /Length \(s.utf8.count) >>\nstream\n\(s)\nendstream" }
        let c = "0.6 g 72 600 300 100 re f"
        return pdfData([
            1: "<< /Type /Catalog /Pages 2 0 R /PageMode /UseAttachments /Outlines 20 0 R /Names << /EmbeddedFiles 10 0 R >> >>",
            2: "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 612 792] >>",
            3: "<< /Type /Page /Parent 2 0 R /Contents 9 0 R >>",
            4: "<< /Type /Page /Parent 2 0 R /Contents 9 0 R /Annots [18 0 R] >>",
            9: stream("", c),
            10: "<< /Names [(data.bin) 14 0 R (hello.txt) 13 0 R (z) 15 0 R] >>",
            13: "<< /Type /Filespec /F (hello.txt) /UF (hello.txt) /Desc (A greeting) /EF << /F 16 0 R >> >>",
            14: "<< /Type /Filespec /F (data.bin) /EF << /F 17 0 R >> >>",
            15: "<< /Type /Filespec /F (external.pdf) >>",
            16: stream("/Type /EmbeddedFile /Subtype /text#2Fplain /Params << /Size \(hello.utf8.count) /CreationDate (D:20251123101500Z) >>", hello),
            17: stream("/Type /EmbeddedFile /Filter /ASCIIHexDecode",
                       dataBin.utf8.map { String(format: "%02X", $0) }.joined() + ">"),
            18: "<< /Type /Annot /Subtype /FileAttachment /Rect [400 600 430 640] /FS 19 0 R /Contents (attached) >>",
            19: "<< /Type /Filespec /F (icon.txt) /EF << /F 23 0 R >> >>",
            23: stream("/Type /EmbeddedFile", hello),
            20: "<< /Type /Outlines /First 21 0 R /Last 21 0 R /Count 1 >>",
            21: "<< /Title (Start) /Parent 20 0 R /Dest [3 0 R /Fit] >>",
        ])
    }

    /// oc.pdf (the Tk smoke case 1w's): `/PageMode /UseOC`; groups Base ON, Extra OFF, Notes,
    /// the radio pair English ON / French OFF under the heading "Languages", Locked (nested under
    /// Notes, locked), Orphan (not in /Order: under "Additional Layers").
    static func layersPDF() -> Data {
        func sq(_ tag: String, _ rgb: String, _ x: Int, _ y: Int) -> String {
            "/OC /\(tag) BDC \(rgb) rg \(x) \(y) 100 100 re f EMC\n"
        }
        let c = sq("oa", "1 0 0", 50, 600) + sq("ob", "0 0 1", 200, 600) + sq("oe", "1 0.5 0", 50, 400) +
            sq("of", "0.5 0 0.5", 200, 400) + sq("ol", "0.3 0.3 0.3", 350, 400) + sq("on", "0 0.5 0.5", 50, 200)
        var objs: [Int: String] = [
            1: "<< /Type /Catalog /Pages 2 0 R /PageMode /UseOC /OCProperties 21 0 R >>",
            2: "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 612 792] >>",
            3: "<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources << /Properties << /oa 10 0 R /ob 11 0 R /oe 13 0 R /of 14 0 R /ol 15 0 R /on 16 0 R >> >> >>",
            4: "<< /Length \(c.utf8.count) >>\nstream\n\(c)endstream",
        ]
        for (k, nm) in [(10, "Base"), (11, "Extra"), (12, "Notes"), (13, "English"), (14, "French"),
                        (15, "Locked"), (16, "Orphan")] {
            objs[k] = "<< /Type /OCG /Name (\(nm)) >>"
        }
        objs[21] = "<< /OCGs [10 0 R 11 0 R 12 0 R 13 0 R 14 0 R 15 0 R 16 0 R] /D << /Name (Default) /OFF [11 0 R 14 0 R] /RBGroups [[13 0 R 14 0 R]] /Locked [15 0 R] /Order [10 0 R 11 0 R [(Languages) 13 0 R 14 0 R] 12 0 R [15 0 R]] >> >>"
        return pdfData(objs)
    }

    /// The bytes of a CGImage (to compare two renders).
    private static func bytes(_ img: CGImage?) -> Data? {
        guard let img, let d = img.dataProvider?.data else { return nil }
        return d as Data
    }

    /// Opens `path` in the sidebar next to `pv` and waits until the panels' content is known.
    private static func openInSidebar(_ path: String, _ pv: PageViewController,
                                      _ sb: SidebarViewController) -> (Document, leanpdf_panel?)? {
        let doc: Document
        do { doc = try Document(url: URL(fileURLWithPath: path)) } catch {
            check(false, "open \(path): \(error.message)")
            return nil
        }
        var loaded = false
        var panel: leanpdf_panel? = nil
        sb.onLoaded = { p in
            loaded = true
            panel = p
        }
        pv.show(doc)
        sb.show(doc, pages: pv)
        pump(limit: 30) { loaded }
        check(loaded, "\((path as NSString).lastPathComponent): the sidebar's content did not arrive")
        sb.onLoaded = nil
        return (doc, panel)
    }

    static func sidebarChecks(_ doc: Document, _ pv: PageViewController, dir: String) {
        let sdir = "\(dir)/sidebar"
        try? FileManager.default.createDirectory(atPath: sdir, withIntermediateDirectories: true)
        let sb = SidebarViewController()
        sb.view.frame = NSRect(x: 0, y: 0, width: 220, height: 600)
        sb.view.layoutSubtreeIfNeeded()
        let n = doc.pageCount
        pv.canvas.scaleOverride = 2
        sb.thumbnails.scaleOverride = 2

        // 1. Thumbnails of the document under test.
        guard let (d0, p0) = openInSidebar(doc.url.path, pv, sb) else { return }
        _ = p0
        sb.isShown = true
        sb.showPanel(LEANPDF_PANEL_THUMBNAILS)
        let th = sb.thumbnails
        th.frame = NSRect(x: 0, y: 0, width: 220, height: 560)
        th.scroll.frame = th.bounds
        th.collection.layoutSubtreeIfNeeded()
        th.updateRenders()
        check(th.slots.count == n, "thumbnails: \(th.slots.count) of \(n) laid out")
        let k = SidebarRules.constants
        if let s = th.slots.first, let t = SidebarRules.thumb(d0, page: 0, quarters: 0) {
            check(s.w == CGFloat(k.width) && s.y == CGFloat(k.top) && UInt32(s.h) == t.height,
                  "thumbnail 1: \(s.w) x \(s.h) at y \(s.y)")
        }
        let wantFirst = SidebarRules.wanted(heights: th.slots.map { UInt32($0.h) }, top: 0, bottom: 560)
        let t0 = Core.nowMs()
        pump(limit: 60) { th.inflight.isEmpty && wantFirst.allSatisfy { th.images[$0] != nil } }
        check(wantFirst.allSatisfy { th.images[$0] != nil }, "thumbnails rendered: \(th.images.keys.sorted()) of \(wantFirst)")
        if let img = th.images[0], let s = th.slots.first {
            let k2 = SidebarRules.scale(w: Int(s.w * 2), h: Int(s.h * 2))
            let ew = Double(s.w) * 2 / Double(1 << k2)
            check(abs(Double(img.width) - ew) <= 2, "thumbnail 1 image \(img.width) px wide, expected about \(ew) (scale \(k2))")
            say(String(format: "thumbnails: %d laid out, %d rendered (%@) in %.0f ms; page 1 %.0f x %.0f pt, image %d x %d px",
                       th.slots.count, th.renderedCount, wantFirst.map { String($0 + 1) }.joined(separator: ","),
                       Core.nowMs() - t0, Double(s.w), Double(s.h), img.width, img.height))
        }
        // The current-page highlight follows the view; a click jumps (recorded in the history).
        if n > 1 {
            pv.goTo(n - 1)
            sb.sync()
            check(th.current == n - 1, "thumbnail highlight on page \(th.current + 1), expected \(n)")
            if let f = th.itemFrame(n - 1) {
                let b = th.band
                check(f.minY >= b.top - 9 && f.maxY <= b.bottom + 9 || f.height > b.bottom - b.top,
                      "the current thumbnail scrolled into view: \(f) in \(b)")
            }
            // Scrolled to the end, thumbnails at the start are not wanted: none stays in flight.
            th.updateRenders()
            let wantEnd = Set(SidebarRules.wanted(heights: th.slots.map { UInt32($0.h) },
                                                  top: UInt64(th.band.top), bottom: UInt64(th.band.bottom)))
            check(th.inflight.keys.allSatisfy { wantEnd.contains($0) }, "thumbnail requests off screen: \(th.inflight.keys.sorted())")
            pump(limit: 60) { th.inflight.isEmpty }
            pv.history.clear()
            th.activate(0)
            check(pv.canvas.currentPage == 0 && pv.history.canBack, "thumbnail click: page \(pv.canvas.currentPage + 1), history \(pv.history.canBack)")
            sb.sync()
            check(th.current == 0, "highlight back on page 1")
            say("thumbnails: highlight follows the view (page \(n) -> 1), \(th.cancelledCount) off-screen requests cancelled, \(th.evictedCount) evicted")
        }

        // 1b. Many pages: requests scrolled off screen are cancelled; at most thumbBudget images.
        var many: [Int: String] = [
            1: "<< /Type /Catalog /Pages 2 0 R >>",
            2: "<< /Type /Pages /Kids [\((0..<60).map { "\(10 + $0) 0 R" }.joined(separator: " "))] /Count 60 /MediaBox [0 0 612 792] >>",
            3: "<< /Length 25 >>\nstream\n0.5 g 72 72 300 300 re f\nendstream",
        ]
        for i in 0..<60 { many[10 + i] = "<< /Type /Page /Parent 2 0 R /Contents 3 0 R >>" }
        let manyPath = "\(sdir)/many.pdf"
        check((try? pdfData(many).write(to: URL(fileURLWithPath: manyPath))) != nil, "write many.pdf")
        if openInSidebar(manyPath, pv, sb) != nil {
            sb.isShown = true
            sb.showPanel(LEANPDF_PANEL_THUMBNAILS)
            th.updateRenders()
            let firstAsked = th.inflight.keys.sorted()
            let clip = th.scroll.contentView
            clip.scroll(to: NSPoint(x: 0, y: max(0, th.collection.frame.height - clip.bounds.height)))
            th.scroll.reflectScrolledClipView(clip)
            check(!firstAsked.isEmpty && th.cancelledCount > 0 && firstAsked.allSatisfy { th.inflight[$0] == nil },
                  "scrolled away: requests for \(firstAsked) cancelled (\(th.cancelledCount))")
            var y: CGFloat = clip.bounds.minY
            while y > 0 {
                pump(limit: 30) { th.inflight.isEmpty }
                y = max(0, y - clip.bounds.height)
                clip.scroll(to: NSPoint(x: 0, y: y))
                th.scroll.reflectScrolledClipView(clip)
            }
            pump(limit: 30) { th.inflight.isEmpty }
            check(th.images.count <= Int(k.budget) && th.evictedCount > 0,
                  "thumbnail budget: \(th.images.count) kept, \(th.evictedCount) evicted (budget \(k.budget))")
            say("thumbnails, 60 pages: \(th.cancelledCount) requests cancelled off screen, \(th.renderedCount) rendered, \(th.images.count) kept, \(th.evictedCount) evicted")
        }

        // 2. The outline (outline.pdf, or the document's own).
        let golden = (doc.url.path as NSString).deletingLastPathComponent
        let outlinePath = ((golden as NSString).deletingLastPathComponent as NSString)
            .appendingPathComponent("pages/outline.pdf")
        if FileManager.default.fileExists(atPath: outlinePath),
           let (od, panel) = openInSidebar(outlinePath, pv, sb) {
            let ol = sb.outline
            check(sb.content.has_outline && !ol.rows.isEmpty, "outline.pdf: outline rows \(ol.rows.count)")
            check(panel == LEANPDF_PANEL_OUTLINE, "outline.pdf: the sidebar opens on the outline (no page mode)")
            check(sb.buttons.contains(LEANPDF_PANEL_OUTLINE) && !sb.buttons.contains(LEANPDF_PANEL_ATTACHMENTS),
                  "outline.pdf: switcher \(sb.buttons.map(\.rawValue))")
            if let i = ol.rows.indices.last(where: { ol.rows[$0].action.kind == LEANPDF_ACTION_GOTO && ol.rows[$0].action.page > 0 })
                ?? ol.rows.indices.first(where: { ol.rows[$0].action.kind == LEANPDF_ACTION_GOTO }) {
                pv.history.clear()
                let target = ol.rows[i].action.page
                ol.activate(i)
                check(pv.canvas.currentPage == min(target, od.pageCount - 1) && pv.history.canBack,
                      "outline item \(i) \"\(ol.rows[i].title)\": page \(pv.canvas.currentPage + 1), expected \(target + 1)")
                say("outline.pdf: \(ol.rows.count) rows (\(ol.visibleIndices.count) shown), item \"\(ol.rows[i].title)\" -> page \(target + 1)")
            } else {
                check(false, "outline.pdf: no item goes to a page")
            }
        }

        // 3. Attachments.
        let attPath = "\(sdir)/att.pdf"
        check((try? attachmentsPDF().write(to: URL(fileURLWithPath: attPath))) != nil, "write att.pdf")
        if let (_, panel) = openInSidebar(attPath, pv, sb) {
            let at = sb.attachments
            check(panel == LEANPDF_PANEL_ATTACHMENTS, "att.pdf: /UseAttachments opens the attachments panel")
            check(sb.buttons == [LEANPDF_PANEL_THUMBNAILS, LEANPDF_PANEL_OUTLINE, LEANPDF_PANEL_ATTACHMENTS],
                  "att.pdf: switcher \(sb.buttons.map(\.rawValue))")
            let names = at.rows.map(\.name)
            check(names == ["data.bin", "hello.txt", "external.pdf", "icon.txt"], "attachments listed: \(names)")
            // Task 11.3f: the tooltip's size probe (Viewer.attProbe), once, only for a size
            // unknown without decoding.
            if let d = at.rows.firstIndex(where: { $0.name == "data.bin" }),
               let h = at.rows.firstIndex(where: { $0.name == "hello.txt" }) {
                check(at.rows[d].sizeText == "?" && at.needsProbe(d) && !at.needsProbe(h),
                      "data.bin's size unknown before decoding (\(at.rows[d].sizeText)), hello.txt's listed")
                check(!at.probe(h) && at.probes == 0, "no probe for a listed size")
                at.table.reloadData()
                at.table.layoutSubtreeIfNeeded()
                let cell = at.table.view(atColumn: 0, row: d, makeIfNecessary: true) ?? at.table
                let tip = at.view(cell, stringForToolTip: 0, point: .zero, userData: nil)
                check(at.probes == 1 && at.probing?.row == d, "the tooltip about to show starts one probe (\(at.probes))")
                check(!at.probe(d) && at.probes == 1, "one probe at a time")
                pump(limit: 30) { at.probing == nil }
                check(at.rows[d].sizeText == "1.0 KB" && at.decoded[d] == true && !at.needsProbe(d),
                      "probed: data.bin \(at.rows[d].sizeText) [tooltip \(tip.replacingOccurrences(of: "\n", with: " / "))]")
                _ = at.view(cell, stringForToolTip: 0, point: .zero, userData: nil)
                check(at.probes == 1 && at.probing == nil, "the probe's result is kept (no second probe)")
                say("attachments: tooltip probe of data.bin -> \(at.rows[d].sizeText) (\(at.probes) probe)")
            }
            // Task 11.3f: a click on the file attachment annotation's icon on page 2, with the
            // sidebar closed on the outline panel, opens the attachments panel and selects its row.
            if let ic = at.icons.first, let i = at.rows.firstIndex(where: { $0.name == "icon.txt" }) {
                check(ic.page == 1 && ic.entry == i && at.iconAt(page: 1, x: 415, y: 620) == i &&
                      at.iconAt(page: 1, x: 300, y: 620) == nil && at.iconAt(page: 0, x: 415, y: 620) == nil,
                      "icon of icon.txt on page \(ic.page + 1) -> row \(ic.entry)")
                sb.choose(LEANPDF_PANEL_OUTLINE)
                sb.isShown = false
                pv.goTo(1)
                waitRenders(pv)
                pv.text.setSelection(nil)
                let before = pv.pill.message
                if let t = pv.canvas.transform(ofPage: 1) {
                    let r = t.rect(ic.rect)
                    let v = CGPoint(x: r.midX, y: r.midY)
                    pv.canvas.pointer?.pointerDown(at: v, clicks: 1, shift: false)
                    pv.canvas.pointer?.pointerUp(at: v)
                    check(sb.isShown && sb.panel == LEANPDF_PANEL_ATTACHMENTS && at.table.selectedRow == i,
                          "icon click: sidebar \(sb.isShown), panel \(sb.panel.rawValue), row \(at.table.selectedRow) (want \(i))")
                    check(pv.pill.message != before && pv.pill.message.hasPrefix("attachment icon.txt (") &&
                          pv.text.links.pendingAlert == nil, "icon click status: \(pv.pill.message)")
                    say("attachments: icon click on page 2 -> \(pv.pill.message)")
                } else {
                    check(false, "att.pdf: page 2 not laid out")
                }
            } else {
                check(false, "att.pdf: no file attachment icon (\(at.icons.count))")
            }
            if let h = at.rows.firstIndex(where: { $0.name == "hello.txt" }) {
                check(at.rows[h].sizeText == "26 B" && at.rows[h].tooltip.contains("A greeting") &&
                      at.rows[h].tooltip.contains("Type: text/plain"), "hello.txt row: \(at.rows[h].sizeText) [\(at.rows[h].tooltip)]")
                let out = "\(sdir)/saved-hello.txt"
                try? FileManager.default.removeItem(atPath: out)
                var msg = ""
                at.save(h, to: URL(fileURLWithPath: out)) { msg = $0 }
                pump(limit: 30) { !msg.isEmpty }
                let saved = FileManager.default.contents(atPath: out)
                check(saved == Data(hello.utf8), "saved hello.txt: \(msg)")
                // The opened PDF is refused (and unchanged).
                let before = FileManager.default.contents(atPath: attPath)
                msg = ""
                at.save(h, to: URL(fileURLWithPath: attPath)) { msg = $0 }
                pump(limit: 30) { !msg.isEmpty }
                check(msg.contains("is the opened document") && FileManager.default.contents(atPath: attPath) == before,
                      "saving over the opened PDF refused: \(msg)")
                say("attachments: \(at.rows.map { "\($0.name) \($0.sizeText)" }.joined(separator: ", ")); \(msg)")
            }
            if let d = at.rows.firstIndex(where: { $0.name == "data.bin" }) {
                let out = "\(sdir)/saved-data.bin"
                try? FileManager.default.removeItem(atPath: out)
                var msg = ""
                at.save(d, to: URL(fileURLWithPath: out)) { msg = $0 }
                pump(limit: 30) { !msg.isEmpty }
                check(FileManager.default.contents(atPath: out) == Data(dataBin.utf8), "saved data.bin: \(msg)")
            }
            if let e = at.rows.firstIndex(where: { $0.name == "external.pdf" }) {
                var msg = ""
                at.save(e, to: URL(fileURLWithPath: "\(sdir)/external.pdf")) { msg = $0 }
                pump(limit: 30) { !msg.isEmpty }
                check(msg.hasPrefix("cannot save attachment external.pdf:") && !FileManager.default.fileExists(atPath: "\(sdir)/external.pdf"),
                      "external file refused: \(msg)")
            }
        }

        // 4. Layers: a toggle changes the state and re-renders the pages and the thumbnails.
        let ocPath = "\(sdir)/oc.pdf"
        check((try? layersPDF().write(to: URL(fileURLWithPath: ocPath))) != nil, "write oc.pdf")
        if let (od, panel) = openInSidebar(ocPath, pv, sb) {
            let ly = sb.layers
            check(panel == LEANPDF_PANEL_LAYERS, "oc.pdf: /UseOC opens the layers panel")
            check(sb.buttons.contains(LEANPDF_PANEL_LAYERS), "oc.pdf: Show Layers button")
            let labels = ly.rows.map(\.label)
            say("layers: \(labels.joined(separator: " | "))")
            check(labels == ["Base", "Extra", "Languages", "English", "French", "Notes", "Locked", "Additional Layers", "Orphan"],
                  "layer rows \(labels)")
            pump(limit: 60) { pv.canvas.pendingCount == 0 }
            sb.isShown = true
            sb.showPanel(LEANPDF_PANEL_THUMBNAILS)
            th.updateRenders()
            pump(limit: 60) { th.inflight.isEmpty && th.images[0] != nil }
            let before = renderBytes(od)
            let thumbsBefore = th.renderedCount
            check(od.layers == nil && ly.checked(1) == false, "Extra starts OFF in the default state")
            let changed = ly.toggle(1)
            check(changed && ly.checked(1) == true && od.layers?.isOn(leanpdf_oc_key(num: 11, gen: 0)) == true,
                  "toggling Extra turns it ON in the document's layers state")
            check(pv.canvas.pendingCount > 0, "the toggle re-renders the visible pages")
            pump(limit: 60) { pv.canvas.pendingCount == 0 && th.inflight.isEmpty && th.images[0] != nil }
            check(th.renderedCount > thumbsBefore, "the toggle re-renders the thumbnails")
            let after = renderBytes(od)
            check(before != nil && after != nil && before != after, "the page renders differently with Extra ON")
            // Radio pair: French ON turns English OFF; the locked group never changes.
            ly.toggle(4)
            check(ly.checked(4) == true && ly.checked(3) == false, "radio: French on, English off")
            check(!ly.toggle(6) && ly.checked(6) == true, "the locked layer does not change")
            check(pv.canvas.errors.isEmpty, "render errors under the layers state: \(pv.canvas.errors)")
            if let rep = snapshot(pv.scrollView, scale: 2) { check(writePNG(rep, "\(sdir)/layers-toggled-2x.png"), "write png") }
            say("layers: \(ly.toggles) toggles; Extra \(ly.checked(1) == true ? "on" : "off"), English \(ly.checked(3) == true ? "on" : "off"), French \(ly.checked(4) == true ? "on" : "off"), Locked \(ly.checked(6) == true ? "on" : "off")")
            // Every open starts with the document's default state again.
            if let (od2, _) = openInSidebar(ocPath, pv, sb) {
                check(od2.layers == nil && ly.checked(1) == false, "a new open starts with the default layers state")
            }
        }

        // 5. Page modes: the panel each opens, the notes.
        let modes: [(String, String, leanpdf_panel?, String?)] = [
            ("thumbs", "/PageMode /UseThumbs", LEANPDF_PANEL_THUMBNAILS, nil),
            ("outlines", "/PageMode /UseOutlines", LEANPDF_PANEL_OUTLINE, nil),
            ("usenone", "/PageMode /UseNone", nil, nil),
            ("oc-without", "/PageMode /UseOC", LEANPDF_PANEL_OUTLINE, nil),
            ("fullscreen", "/PageMode /FullScreen /ViewerPreferences << /NonFullScreenPageMode /UseThumbs >>", nil, ViewNavNote.fullScreen),
        ]
        var lines: [String] = []
        for (name, cat, want, note) in modes {
            let path = "\(sdir)/mode-\(name).pdf"
            guard (try? settingsPDF(cat, title: "unused").write(to: URL(fileURLWithPath: path))) != nil,
                  let (md, panel) = openInSidebar(path, pv, sb) else { continue }
            lines.append("\(name): panel \(panel.map { String($0.rawValue) } ?? "closed"), pill \(pv.pill.message)")
            check(panel == want, "\(name): panel \(panel.map { String($0.rawValue) } ?? "closed"), expected \(want.map { String($0.rawValue) } ?? "closed")")
            check(!pv.pill.message.contains("sidebar panel"), "\(name): no sidebar-panel note any more")
            if let note { check(pv.pill.message.contains(note), "\(name): pill \(pv.pill.message)") }
            if name == "fullscreen" {
                check(SidebarRules.onLoad(pageMode: md.settings.nonFullScreenMode, sb.content) == LEANPDF_PANEL_THUMBNAILS,
                      "leaving full screen opens /NonFullScreenPageMode's panel")
            }
        }
        for l in lines { say("page mode \(l)") }

        // 6. The identity line of a full-screen state (the strip, without entering full screen).
        let idl = IdentityLine(pages: pv)
        let url = URL(fileURLWithPath: attPath)
        let scrollBefore = pv.scrollView.frame
        idl.sync(show: true, url: url)
        let want = "LeanPDF is showing att.pdf (\(attPath)) - this line is drawn by LeanPDF, never by the document"
        check(idl.shown && idl.strip.text == want, "identity line: \(idl.strip.text)")
        check(idl.strip.superview === pv.view && pv.scrollView.frame.minY >= IdentityStrip.height - 0.5 &&
              !pv.scrollView.frame.intersects(idl.strip.frame), "the page area ends above the identity line: \(pv.scrollView.frame) / \(idl.strip.frame)")
        let tricky = IdentityLine.text(for: URL(fileURLWithPath: "/tmp/x\u{202E}fdp.pdf"))
        check(tricky.contains("x fdp.pdf") && !tricky.contains("\u{202E}"), "bidi override blanked: \(tricky)")
        if let rep = snapshot(pv.view, scale: 2) { check(writePNG(rep, "\(sdir)/identity-2x.png"), "write png") }
        idl.sync(show: false, url: nil)
        check(!idl.shown && idl.strip.superview == nil && pv.scrollView.frame == scrollBefore, "identity line removed")
        say("identity line: \(want)")
        pv.canvas.scaleOverride = 2
        clipViewInsets()
        pageAreaBesideSidebar(doc, dir: sdir)
    }

    // MARK: the page area beside the sidebar (task 28.10)

    /// The clip view alone, with a left inset set by hand (as macOS 26 sets the floating
    /// sidebar's): a page narrower than the area right of it is centred there, a wider one
    /// scrolls from its left edge to its right edge there; without an inset as before.
    private static func clipViewInsets() {
        let sv = PageScrollView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        let clip = CenteringClipView(frame: sv.bounds)
        sv.contentView = clip
        sv.automaticallyAdjustsContentInsets = false
        sv.allowsMagnification = true
        sv.minMagnification = 0.25
        let doc = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        sv.documentView = doc
        var log: [String] = []
        // (left inset, right inset, document width, magnification, least x, greatest x)
        let cases: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0, 0, 500, 1, -200, -200), (0, 0, 2000, 1, 0, 1100),
            (220, 0, 500, 1, -310, -310), // 90 points on both sides of the page in the area's 680
            (220, 0, 680, 1, -220, -220), (220, 0, 800, 1, -220, -100), // between area and window
            (220, 0, 2000, 1, -220, 1100), (220, 0, 5000, 1, -220, 4100),
            (220, 30, 500, 1, -295, -295), (220, 30, 2000, 1, -220, 1130),
            (220, 0, 500, 0.5, -870, -870), // the area is 1360 of the magnified view's 1800
        ]
        for (left, right, width, mag, low, high) in cases {
            sv.magnification = 1
            sv.contentInsets = NSEdgeInsets(top: 0, left: left, bottom: 0, right: right)
            doc.setFrameSize(NSSize(width: width, height: 3000))
            sv.tile()
            sv.magnification = mag
            let ends = clip.scrollEnds
            let a = ends.low.x, b = ends.high.x
            check(abs(a - low) <= 1 && abs(b - high) <= 1,
                  "clip view, insets \(left) and \(right), document \(width) at \(mag): x \(a) to \(b), expected \(low) to \(high)")
            log.append("\(Int(left))/\(Int(right)) \(Int(width)): \(Int(a))...\(Int(b))")
        }
        say("clip view, insets left/right and document width: x \(log.joined(separator: "; "))")
    }

    /// Whether the pages can be seen whole beside the sidebar: scrolled to the left end, the
    /// widest page's left edge (with its margin) lies at the area's left end; to the right end,
    /// its right edge at the area's; pages narrower than the area are centred in it at both. The
    /// area is measured from the sidebar's own frame, not from the scroll view's insets. `root`
    /// holds both. The problems (none: all well) and the numbers, as positions in `root`.
    static func pageEdges(_ pv: PageViewController, sidebar: NSView?, in root: NSView) -> (problems: [String], text: String) {
        let clip = pv.scrollView.contentView
        let all = pv.canvas.places.compactMap { pv.canvas.rect(ofPage: $0.page) }
        guard let first = all.first else { return (["no page is laid out"], "") }
        let pages = all.dropFirst().reduce(first) { $0.union($1) }
        let view = pv.view.convert(pv.view.bounds, to: root)
        let low = max(view.minX, sidebar.map { $0.convert($0.bounds, to: root).maxX } ?? view.minX)
        let bar = pv.scrollView.scrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let high = view.maxX - bar
        let old = clip.bounds.origin
        func at(_ x: CGFloat) -> NSRect {
            clip.scroll(to: clip.constrainBoundsRect(NSRect(x: x, y: old.y, width: clip.bounds.width, height: clip.bounds.height)).origin)
            pv.scrollView.reflectScrolledClipView(clip)
            return pv.canvas.convert(pages, to: root)
        }
        let l = at(-1e6), r = at(1e6)
        clip.scroll(to: old)
        pv.scrollView.reflectScrolledClipView(clip)
        var problems: [String] = []
        let margin: CGFloat = 12
        if pages.width + 2 <= high - low {
            // The margin of a page as wide as the area; the scroller counted although not shown.
            if l.minX < low - 0.5 || r.maxX > high + bar + 0.5 { problems.append("the pages are not wholly in the area") }
            if abs(l.midX - (low + high) / 2) > bar / 2 + 1.5 || abs(l.minX - r.minX) > 1 { problems.append("the pages are not centred in the area") }
        } else {
            if l.minX < low - 0.5 || l.minX > low + margin { problems.append("the left edge is not at the area's left end") }
            if r.maxX > high + 0.5 || r.maxX < high - margin { problems.append("the right edge is not at the area's right end") }
        }
        let text = String(format: "area %.0f...%.0f, pages %.0f wide: left edge at %.1f, right edge at %.1f",
                          low, high, pages.width, l.minX, r.maxX)
        return (problems.map { "\($0) (\(text))" }, text)
    }

    /// The document window's own split view (the window is never shown): the sidebar shown,
    /// resized and hidden lays the pages out again for the area right of it and recomputes a fit
    /// zoom; at every zoom both edges of the page can be reached there. In both arrangements: the
    /// page view under the floating sidebar (macOS 26) and beside it (before).
    private static func pageAreaBesideSidebar(_ doc: Document, dir: String) {
        let wc = DocumentWindowController()
        guard let window = wc.window, let split = window.contentViewController as? NSSplitViewController,
              split.splitViewItems.count == 2, let root = window.contentView else {
            check(false, "the document window has no split view")
            return
        }
        window.setFrameAutosaveName("") // no frame is saved into the defaults
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 980, height: 700))
        // Five pages, for the keys that turn a page at the area's ends.
        let path = "\(dir)/five.pdf"
        guard (try? settingsPDF("", title: "Five").write(to: URL(fileURLWithPath: path))) != nil,
              let five = try? Document(url: URL(fileURLWithPath: path)) else {
            check(false, "the five-page fixture does not open")
            return
        }
        let pv = wc.pages
        pv.canvas.scaleOverride = 2
        window.layoutIfNeeded()
        var tried: Set<Bool> = []
        for under in [true, false] {
            #if compiler(>=6.2) // the macOS 26 SDK
            if #available(macOS 26, *) { split.splitViewItems[1].automaticallyAdjustsSafeAreaInsets = under }
            #endif
            wc.setSidebar(shown: false)
            pv.show(doc)
            areaChecks(wc, split.splitView, root, &tried)
            turnAtEnds(wc, doc, five)
        }
        say("page area beside the sidebar: page view under the sidebar \(tried.contains(true) ? "checked" : "not on this macOS"), beside it \(tried.contains(false) ? "checked" : "not checked")")
        pv.show(nil)
    }

    /// With the sidebar open, in the page scroll mode: an arrow key at the area's right or left
    /// end turns the page, both for a page centred in the area and for a wider one.
    private static func turnAtEnds(_ wc: DocumentWindowController, _ doc: Document, _ five: Document) {
        let pv = wc.pages
        wc.setSidebar(shown: true)
        pv.show(five)
        pump(limit: 0.4) { false }
        pv.setModes(ViewModes(scroll: LEANPDF_SCROLL_PAGE.rawValue, spread: LEANPDF_SPREAD_NONE.rawValue))
        let clip = pv.clipView
        guard let right = key(function(NSRightArrowFunctionKey), .function),
              let left = key(function(NSLeftArrowFunctionKey), .function) else { return }
        let inset = pv.scrollView.contentInsets.left
        for pct: UInt32 in [50, 400] {
            pv.setZoom(ZoomModel.percent(pct))
            clip.scroll(to: NSPoint(x: clip.scrollEnds.high.x, y: clip.bounds.origin.y))
            pv.canvas.keyDown(with: right)
            let next = pv.canvas.currentPage + 1
            clip.scroll(to: NSPoint(x: clip.scrollEnds.low.x, y: clip.bounds.origin.y))
            pv.canvas.keyDown(with: left)
            let back = pv.canvas.currentPage + 1
            check(next == 2 && back == 1, "left inset \(inset), \(pct) %: the right arrow at the right end shows page \(next), the left arrow at the left end then page \(back)")
        }
        pv.show(doc)
        wc.setSidebar(shown: false)
        pump(limit: 0.4) { false }
    }

    private static func areaChecks(_ wc: DocumentWindowController, _ split: NSSplitView, _ root: NSView, _ tried: inout Set<Bool>) {
        let pv = wc.pages
        // The layout after a change of the sidebar is coalesced: wait for it, never ask for it.
        func settle() {
            root.window?.layoutIfNeeded()
            pump(limit: 0.4) { false }
        }
        func edges(_ what: String) {
            let shown = wc.sidebar.isShown
            let res = pageEdges(pv, sidebar: shown ? wc.sidebar.view : nil, in: root)
            check(res.problems.isEmpty, "\(what): \(res.problems.joined(separator: "; "))")
            say("  \(what): \(res.text)")
        }
        func choice(_ k: leanpdf_zoom_kind) -> leanpdf_zoom_choice { leanpdf_zoom_choice(kind: k.rawValue, pct: 0) }
        func pageWidth() -> CGFloat { pv.canvas.rect(ofPage: 0)?.width ?? 0 }
        pv.setZoom(choice(LEANPDF_ZOOM_PAGE_WIDTH))
        settle()
        let closed = pageWidth()
        edges("sidebar closed, Page Width")

        // Shown, resized and hidden: Page Width follows the area.
        wc.setSidebar(shown: true)
        split.setPosition(220, ofDividerAt: 0)
        settle()
        let left = pv.scrollView.contentInsets.left
        tried.insert(left > 0)
        let how = left > 0 ? "page view under the sidebar" : "page view beside the sidebar"
        let side = wc.sidebar.view.frame.width
        let open = pageWidth()
        check(abs((closed - open) - side) <= 12, "\(how): Page Width \(closed) -> \(open) with a sidebar of \(side)")
        edges("\(how), Page Width")
        let area = wc.sidebar.view.convert(wc.sidebar.view.bounds, to: root).maxX
        for (name, v) in [("pill", pv.pill as NSView), ("label", pv.emptyLabel as NSView)] {
            let mid = v.convert(v.bounds, to: root).midX
            let want = (area + root.bounds.maxX) / 2
            check(abs(mid - want) <= 1, "\(how): the \(name)'s centre is at \(mid), the area's at \(want)")
        }
        split.setPosition(300, ofDividerAt: 0)
        settle()
        let wider = wc.sidebar.view.frame.width, narrower = pageWidth()
        check(wider > side + 40, "the sidebar did not get wider: \(side) -> \(wider)")
        check(abs((open - narrower) - (wider - side)) <= 12, "\(how), wider sidebar: Page Width \(open) -> \(narrower) for \(side) -> \(wider)")
        edges("\(how), sidebar \(Int(wider)), Page Width")
        // A drag of its edge (or its animation) changes the area on every frame: the pages are
        // laid out again when it rests, not on each of them.
        var layouts = 0
        let changed = pv.onViewChange
        pv.onViewChange = {
            layouts += 1
            changed?()
        }
        for k in 1...20 {
            split.setPosition(300 - CGFloat(4 * k), ofDividerAt: 0)
            root.window?.layoutIfNeeded()
            pump(limit: 0.01) { false }
        }
        settle()
        let dragged = layouts, dragWidth = pageWidth()
        pv.onViewChange = changed
        check(dragged >= 1 && dragged <= 5 && abs(dragWidth - open) <= 12,
              "\(how): 20 steps of the sidebar's edge gave \(dragged) layouts, Page Width \(dragWidth), expected about \(open)")
        say("  \(how): \(dragged) layout(s) after 20 steps of the sidebar's edge")
        split.setPosition(300, ofDividerAt: 0)
        settle()

        for pct: UInt32 in [50, 100, 125, 400, 800] {
            pv.setZoom(ZoomModel.percent(pct))
            settle()
            edges("\(how), sidebar \(Int(wider)), \(pct) %")
        }

        // Always-shown scrollers (a mouse) take their width from the right end.
        let style = pv.scrollView.scrollerStyle
        for st in [NSScroller.Style.legacy, .overlay] {
            pv.scrollView.scrollerStyle = st
            let name = st == .legacy ? "always-shown scrollers" : "overlay scrollers"
            for pct: UInt32 in [50, 400] {
                pv.setZoom(ZoomModel.percent(pct))
                settle()
                edges("\(how), \(name), \(pct) %")
            }
            pv.setZoom(choice(LEANPDF_ZOOM_PAGE_WIDTH))
            settle()
            edges("\(how), \(name), Page Width")
        }
        pv.scrollView.scrollerStyle = style

        // At 400 %: what is at the area's left end stays there when the sidebar goes and comes.
        pv.setZoom(ZoomModel.percent(400))
        settle()
        let clip = pv.scrollView.contentView
        func atLeft() -> CGFloat { clip.bounds.origin.x + pv.scrollView.contentInsets.left }
        for x: CGFloat in [0, 700] {
            clip.scroll(to: NSPoint(x: x - pv.scrollView.contentInsets.left, y: clip.bounds.origin.y))
            wc.setSidebar(shown: false)
            settle()
            let without = atLeft()
            wc.setSidebar(shown: true)
            settle()
            let with = atLeft()
            check(abs(without - x) <= 1 && abs(with - x) <= 1, "\(how), 400 %: x \(x) at the left end became \(without) without and \(with) with the sidebar")
        }
        // The arrow keys reach both ends of the page and no farther (a press at an end turns the page).
        func press(_ code: Int, over d: CGFloat) {
            guard let e = key(function(code), .function) else { return }
            for _ in 0..<max(0, Int((d / 40).rounded(.up))) { pv.canvas.keyDown(with: e) }
        }
        pv.setModes(ViewModes(scroll: LEANPDF_SCROLL_PAGE.rawValue, spread: LEANPDF_SPREAD_NONE.rawValue))
        pv.show(page: 0, .dest(left: nil, top: nil))
        settle()
        let ends = pv.clipView.scrollEnds
        let lowX = ends.low.x, highX = ends.high.x
        press(NSRightArrowFunctionKey, over: highX - clip.bounds.origin.x)
        let right = clip.bounds.origin.x, page = pv.canvas.currentPage
        check(abs(right - highX) <= 0.5 && page == 0, "\(how): the right arrow stops at \(right) on page \(page + 1), the end is \(highX)")
        press(NSLeftArrowFunctionKey, over: highX - lowX)
        let leftmost = clip.bounds.origin.x
        check(abs(leftmost - lowX) <= 0.5, "\(how): the left arrow stops at \(leftmost), the end is \(lowX)")
        pv.setModes(.start)
        pv.setZoom(choice(LEANPDF_ZOOM_PAGE_WIDTH))

        wc.setSidebar(shown: false)
        settle()
        let again = pageWidth()
        check(abs(again - closed) <= 1, "\(how): Page Width without the sidebar again \(again), before \(closed)")
        edges("sidebar closed again, Page Width")
    }

    /// Page 1 of `doc` rendered at 1x under its current layers state (the bytes).
    private static func renderBytes(_ doc: Document) -> Data? {
        var result: RenderResult? = nil
        let id = Rendering.submit(doc, page: 0, key: ZoomKey(num: 1, den: 1, rotation: 0),
                                  priority: Int32(LEANPDF_PRIO_CURRENT)) { result = $0 }
        guard id != 0 else { return nil }
        pump(limit: 60) { result != nil }
        return bytes(result?.image)
    }
}

/// The notes the self-test looks for.
enum ViewNavNote {
    static let fullScreen = OpenSettings.fullScreenNote
}
