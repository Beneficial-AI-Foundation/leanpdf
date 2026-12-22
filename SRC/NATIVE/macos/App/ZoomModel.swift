// ZoomModel.swift — the zoom and rotation rules of the Tk viewer, called through
// leanpdf_view.h (task 11.3c1). Plan.md §6 Phase 11; SRC/DOC/macos-design.md §1 ("the zoom model
// (ZoomChoice presets, Automatic Zoom, quantised 1/64 px/pt, View.stepInZ/stepOutZ, zoom
// anchored at the pointer or window centre — C2's View.reanchor) ... rotation") and §3
// decision 1 (nothing proven is reimplemented: every rule here is one C call into the Lean
// function the Tk viewer uses). Swift only converts numbers.

import CoreGraphics
import LeanPdfC

/// Wrappers over the zoom, rotation and anchoring calls of `leanpdf_view.h`. Each returns nil
/// when the C call fails (bad input or an unrepresentable result).
@MainActor enum ZoomModel {
    static let auto = leanpdf_zoom_choice(kind: LEANPDF_ZOOM_AUTO.rawValue, pct: 0)

    /// A zoom choice from a toolbar preset.
    static func choice(_ p: ZoomPresetSpec) -> leanpdf_zoom_choice {
        leanpdf_zoom_choice(kind: p.kind, pct: p.pct)
    }

    /// A fixed percentage.
    static func percent(_ pct: UInt32) -> leanpdf_zoom_choice {
        leanpdf_zoom_choice(kind: LEANPDF_ZOOM_PERCENT.rawValue, pct: pct)
    }

    static func same(_ a: leanpdf_zoom_choice, _ b: leanpdf_zoom_choice) -> Bool {
        a.kind == b.kind && (a.kind != LEANPDF_ZOOM_PERCENT.rawValue || a.pct == b.pct)
    }

    /// Equal rationals (the core returns them in lowest terms).
    static func same(_ a: leanpdf_rat, _ b: leanpdf_rat) -> Bool { a.num == b.num && a.den == b.den }

    /// The view constants (margin, zoom range, pixel cap).
    static let constants: leanpdf_view_constants? = {
        var c = leanpdf_view_constants()
        return leanpdf_view_get_constants(&c) == 0 ? c : nil
    }()

    /// ZoomChoice.label ("Automatic Zoom", "33%").
    static func label(_ c: leanpdf_zoom_choice) -> String {
        Core.take(leanpdf_view_zoom_label(c)) ?? "Zoom"
    }

    /// The screen's pixels per point as an exact rational (backing scale factors are 1, 2 or 3
    /// in practice; 1/64 steps cover any other).
    static func scaling(_ backing: CGFloat) -> leanpdf_rat { Core.rat(Double(backing)) }

    /// View.pctZoom.
    static func pctZoom(_ pct: UInt32, scaling: leanpdf_rat) -> leanpdf_rat? {
        var out = leanpdf_rat()
        return leanpdf_view_pct_zoom(pct, scaling, &out) == 0 ? out : nil
    }

    /// View.zoomPct (rounded to the nearest percent).
    static func zoomPct(_ z: leanpdf_rat, scaling: leanpdf_rat) -> UInt32? {
        var pct: UInt32 = 0
        return leanpdf_view_zoom_pct(z, scaling, &pct) == 0 ? pct : nil
    }

    /// View.quant (down to a multiple of 1/64, at least 1/64).
    static func quant(_ z: leanpdf_rat) -> leanpdf_rat? {
        var out = leanpdf_rat()
        return leanpdf_view_quant(z, &out) == 0 ? out : nil
    }

    /// The zoom Zoom In / Zoom Out step from: the fixed percentage's zoom, or the one a fit
    /// mode came out at (`base`, the layout's) — Viewer.zoom's `cur`.
    static func current(_ c: leanpdf_zoom_choice, base: leanpdf_rat, scaling: leanpdf_rat) -> leanpdf_rat {
        if c.kind == LEANPDF_ZOOM_PERCENT.rawValue, let z = pctZoom(c.pct, scaling: scaling) { return z }
        return base
    }

    /// View.stepInZ / stepOutZ: the percentage to go to, nil at the end of the range.
    static func step(in zoomIn: Bool, from z: leanpdf_rat, scaling: leanpdf_rat) -> UInt32? {
        var pct: UInt32 = 0
        let r = zoomIn ? leanpdf_view_step_in(z, scaling, &pct) : leanpdf_view_step_out(z, scaling, &pct)
        return r == 1 ? pct : nil
    }

    /// The percentage a pinch ends at: the layout's zoom times the gesture's magnification,
    /// quantised (View.quant) and shown as a percentage (View.zoomPct), kept in the zoom
    /// range [View.minPct, View.maxPct].
    static func pinchPct(base: leanpdf_rat, magnification: CGFloat, scaling: leanpdf_rat) -> UInt32? {
        let zb = Double(base.num) / Double(base.den)
        guard zb > 0, magnification.isFinite, magnification > 0,
              let z = quant(Core.rat(zb * Double(magnification))),
              let pct = zoomPct(z, scaling: scaling) else { return nil }
        let lo = constants?.min_pct ?? 25, hi = constants?.max_pct ?? 800
        return min(max(pct, lo), hi)
    }

    /// View.rotCw / rotCcw (degrees).
    static func rotate(_ deg: UInt32, clockwise: Bool) -> UInt32 {
        var info = leanpdf_rotation_info()
        let zero = leanpdf_rat(num: 0, den: 1), one = leanpdf_rat(num: 1, den: 1)
        var box = leanpdf_rat_box(llx: zero, lly: zero, urx: one, ury: one)
        guard leanpdf_view_rotation(deg, &box, &info) == 0 else { return deg }
        return clockwise ? info.cw : info.ccw
    }

    /// View.reanchor (C2): where the page point shown at `q` (pixels from the page image's
    /// top-left) in view (z, rot) is shown in view (z2, rot2).
    static func reanchor(z: leanpdf_rat, rot: UInt32, z2: leanpdf_rat, rot2: UInt32,
                         box: leanpdf_rat_box, q: CGPoint) -> CGPoint? {
        var b = box
        var out = leanpdf_rat_point()
        let qp = leanpdf_rat_point(x: Core.rat(Double(q.x)), y: Core.rat(Double(q.y)))
        guard leanpdf_view_reanchor(z, rot, z2, rot2, &b, qp, &out) == 0,
              out.x.den > 0, out.y.den > 0 else { return nil }
        return CGPoint(x: Double(out.x.num) / Double(out.x.den), y: Double(out.y.num) / Double(out.y.den))
    }

    /// Geom.toScreen (C2, task 11.3c2): where page point (x, y) (page units) is shown at zoom `z`
    /// and rotation `rot` of `box`, in pixels from the page image's top-left (a destination).
    static func toScreen(z: leanpdf_rat, rot: UInt32, box: leanpdf_rat_box, x: leanpdf_rat,
                         y: leanpdf_rat) -> CGPoint? {
        var b = box
        var out = leanpdf_rat_point()
        guard leanpdf_view_to_screen(z, rot, &b, leanpdf_rat_point(x: x, y: y), &out) == 0,
              out.x.den > 0, out.y.den > 0 else { return nil }
        return CGPoint(x: double(out.x), y: double(out.y))
    }

    static func double(_ q: leanpdf_rat) -> Double { q.den > 0 ? Double(q.num) / Double(q.den) : 0 }

    // MARK: deep zoom (task 16.13, issue #38)

    /// View.tileSide (512 page-image pixels), as leanpdf_view_tiling reports it; 512 when the
    /// call fails.
    static let tileSide: UInt32 = {
        let zero = leanpdf_rat(num: 0, den: 1), one = leanpdf_rat(num: 1, den: 1)
        var box = leanpdf_rat_box(llx: zero, lly: zero, urx: one, ury: one)
        var t = leanpdf_tiling()
        return leanpdf_view_tiling(1, one, 0, &box, &t) == 0 && t.tile_side > 0 ? t.tile_side : 512
    }()

    /// View.tiled / pageImageSize / backdropZoom of a page box at zoom `z` and rotation `rot`
    /// (degrees), at the pixel cap `maxPixels` (constants.page_pixels).
    static func tiling(maxPixels: UInt64, z: leanpdf_rat, rot: UInt32, box: leanpdf_rat_box) -> leanpdf_tiling? {
        var b = box
        var t = leanpdf_tiling()
        return leanpdf_view_tiling(maxPixels, z, rot, &b, &t) == 0 ? t : nil
    }

    /// View.tilesFor: the grid tiles of a `width` x `height` page image meeting `band` (page-image
    /// pixels), clipped to the page, then a `ring` tiles wide around them — the visible tiles
    /// first (row-major), then the ring. nil when the call fails.
    static func tiles(width: UInt64, height: UInt64, band: leanpdf_band, side: UInt32,
                      ring: UInt32) -> [leanpdf_tile]? {
        let n = leanpdf_view_tiles(width, height, band, side, ring, nil, 0)
        guard n >= 0 else { return nil }
        if n == 0 { return [] }
        var buf = [leanpdf_tile](repeating: leanpdf_tile(), count: Int(n))
        let got = buf.withUnsafeMutableBufferPointer { p in
            leanpdf_view_tiles(width, height, band, side, ring, p.baseAddress, p.count)
        }
        return got == n ? buf : nil
    }
}
