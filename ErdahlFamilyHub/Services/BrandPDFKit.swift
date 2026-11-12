import Foundation
import UIKit

/// Shared BrightDoor brand toolkit for the generated PDFs (pediatrician
/// summary, baby book): palette, type, the BrightDoor mark, and a
/// paginating canvas with consistent header/footer chrome. Everything here
/// draws with `NSAttributedString`/`UIBezierPath`/`CGContext` only, so text
/// stays real and selectable in the output PDF.
enum BrandPDF {
    // MARK: Palette — Nordic Sage brand, sampled from AppIcon.png so the
    // mark and the page chrome match exactly. Same hex-to-`UIColor` technique
    // as `HearthPalette.rgb`, kept local here since this toolkit is only for
    // the generated PDFs, not the live app theme.
    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    static let cream = rgb(0xF7F2EA)
    static let paper = UIColor.white
    static let slate = rgb(0x3E4A52)
    static let sage = rgb(0x7B9E7F)
    static let amber = rgb(0xDE9B4C)
    static let terracotta = rgb(0xC75740)
    static let mauve = rgb(0x8C6B7D)
    static let slateMuted = slate.withAlphaComponent(0.62)
    static let slateFaint = slate.withAlphaComponent(0.38)
    static let hairline = slate.withAlphaComponent(0.14)

    static func tint(_ color: UIColor, _ alpha: CGFloat) -> UIColor { color.withAlphaComponent(alpha) }

    // MARK: Type — serif (New York, via the system `.serif` design) for
    // titles to echo the app's "Jack" headings; rounded/system for numbers
    // and body, matching `HearthFont`/`HeroStat`'s treatment elsewhere.
    private static func font(_ size: CGFloat, weight: UIFont.Weight, design: UIFontDescriptor.SystemDesign) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(design) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    static func serif(_ size: CGFloat, weight: UIFont.Weight = .bold) -> UIFont { font(size, weight: weight, design: .serif) }
    static func rounded(_ size: CGFloat, weight: UIFont.Weight = .semibold) -> UIFont { font(size, weight: weight, design: .rounded) }
    static func sans(_ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont { .systemFont(ofSize: size, weight: weight) }

    enum Font {
        static let coverTitle = BrandPDF.serif(40)
        static let coverSubtitle = BrandPDF.sans(12)
        static let coverMeta = BrandPDF.sans(9.5, weight: .bold)
        static let pageTitle = BrandPDF.serif(21)
        static let pageSubtitle = BrandPDF.sans(10.5)
        static let wordmark = BrandPDF.sans(11.5, weight: .bold)
        static let sectionLabel = BrandPDF.sans(9.5, weight: .bold)
        static let tileValue = BrandPDF.rounded(20, weight: .bold)
        static let tileLabel = BrandPDF.sans(8, weight: .bold)
        static let tableHeader = BrandPDF.sans(8.8, weight: .bold)
        static let tableBody = BrandPDF.sans(9.5)
        static let kvLabel = BrandPDF.sans(9, weight: .bold)
        static let kvValue = BrandPDF.sans(9.8)
        static let body = BrandPDF.sans(10.5)
        static let caption = BrandPDF.sans(8.5)
        static let chartLabel = BrandPDF.sans(7.8)
        static let chartValue = BrandPDF.rounded(9.5, weight: .bold)
        static let entryMeta = BrandPDF.sans(8, weight: .bold)
        static let entryTitle = BrandPDF.serif(13)
        static let footer = BrandPDF.sans(7.6)
    }
}

/// Vector reproduction of `Assets.xcassets/AppIcon.appiconset/AppIcon.png`
/// (sun + three hills, cream background) so the mark stays crisp at any
/// print size. Geometry fit from the source PNG in a 1024x1024 icon space,
/// top-down (y increases downward, same as this renderer's coordinate
/// system) — see the circle centers/radii below.
enum BrightDoorLogoMark {
    private static let iconSize: CGFloat = 1024
    private static let sunCenter = CGPoint(x: 512, y: 430)
    private static let sunRadius: CGFloat = 200
    private static let sunRingRadius: CGFloat = 158
    private static let sunRingWidth: CGFloat = 13
    private static let sunRingDash: CGFloat = 24
    private static let sageCenter = CGPoint(x: 262, y: 1000)
    private static let sageRadius: CGFloat = 354
    private static let terracottaCenter = CGPoint(x: 785, y: 1029)
    private static let terracottaRadius: CGFloat = 357
    private static let mauveCenter = CGPoint(x: 512, y: 1247)
    private static let mauveRadius: CGFloat = 368
    private static let mauveCrestRadius: CGFloat = 375.5
    private static let mauveCrestWidth: CGFloat = 14
    private static let mauveCrestDash: CGFloat = 20
    /// Measured arc span in degrees, atan2(dy,dx) convention — matches this
    /// renderer's y-down coordinate space directly, so these angles can be
    /// used as `UIBezierPath` start/end angles with no sign flip.
    private static let mauveCrestStartDegrees: CGFloat = -125
    private static let mauveCrestEndDegrees: CGFloat = -55

    /// Draws the full mark (sun, dashed ring, three hills) clipped to a
    /// rounded square, into `rect`.
    static func draw(in rect: CGRect, cornerRatio: CGFloat = 0.22) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        defer { context.restoreGState() }

        UIBezierPath(roundedRect: rect, cornerRadius: rect.width * cornerRatio).addClip()
        BrandPDF.cream.setFill()
        UIBezierPath(rect: rect).fill()

        let scale = rect.width / iconSize
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: rect.minX + p.x * scale, y: rect.minY + p.y * scale) }
        func length(_ v: CGFloat) -> CGFloat { v * scale }

        circle(center: point(sageCenter), radius: length(sageRadius), fill: BrandPDF.sage)
        circle(center: point(terracottaCenter), radius: length(terracottaRadius), fill: BrandPDF.terracotta)

        circle(center: point(sunCenter), radius: length(sunRadius), fill: BrandPDF.amber)
        let ring = UIBezierPath(arcCenter: point(sunCenter), radius: length(sunRingRadius), startAngle: 0, endAngle: .pi * 2, clockwise: true)
        ring.lineWidth = max(length(sunRingWidth), 0.6)
        ring.setLineDash([max(length(sunRingDash), 1.2), max(length(sunRingDash), 1.2)], count: 2, phase: 0)
        BrandPDF.cream.setStroke()
        ring.stroke()

        circle(center: point(mauveCenter), radius: length(mauveRadius), fill: BrandPDF.mauve)
        let crest = UIBezierPath(
            arcCenter: point(mauveCenter),
            radius: length(mauveCrestRadius),
            startAngle: mauveCrestStartDegrees * .pi / 180,
            endAngle: mauveCrestEndDegrees * .pi / 180,
            clockwise: true
        )
        crest.lineWidth = max(length(mauveCrestWidth), 0.6)
        crest.setLineDash([max(length(mauveCrestDash), 1), max(length(mauveCrestDash), 1)], count: 2, phase: 0)
        BrandPDF.cream.setStroke()
        crest.stroke()
    }

    /// A wide crop of the same three hills (no sun, no square clip) for the
    /// baby book cover's horizon motif. `rect` is the visible band; hills
    /// are anchored to its bottom edge and clipped to its bounds.
    static func drawHillBand(in rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        defer { context.restoreGState() }

        UIBezierPath(rect: rect).addClip()
        let scale = rect.width / iconSize
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + p.x * scale, y: rect.maxY - (iconSize - p.y) * scale)
        }
        func length(_ v: CGFloat) -> CGFloat { v * scale }

        circle(center: point(sageCenter), radius: length(sageRadius), fill: BrandPDF.sage)
        circle(center: point(terracottaCenter), radius: length(terracottaRadius), fill: BrandPDF.terracotta)
        circle(center: point(mauveCenter), radius: length(mauveRadius), fill: BrandPDF.mauve)

        let crest = UIBezierPath(
            arcCenter: point(mauveCenter),
            radius: length(mauveCrestRadius),
            startAngle: mauveCrestStartDegrees * .pi / 180,
            endAngle: mauveCrestEndDegrees * .pi / 180,
            clockwise: true
        )
        crest.lineWidth = max(length(mauveCrestWidth), 0.6)
        crest.setLineDash([max(length(mauveCrestDash), 1), max(length(mauveCrestDash), 1)], count: 2, phase: 0)
        BrandPDF.cream.setStroke()
        crest.stroke()
    }

    private static func circle(center: CGPoint, radius: CGFloat, fill: UIColor) {
        let path = UIBezierPath(arcCenter: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: true)
        fill.setFill()
        path.fill()
    }
}

/// A tile value/label pair for `BrandPDFCanvas.statTiles`.
struct BrandPDFStat {
    var value: String
    var label: String
    var accent: UIColor
}

/// A bar for `BrandPDFCanvas.barChart`.
struct BrandPDFBar {
    var label: String
    var value: Double
    var accent: UIColor
}

/// Top-down paginating canvas shared by the pediatrician report and baby
/// book writers: draws page chrome (logo + wordmark + title + child name
/// header, brand/child/date/page-number footer) on every page, and offers
/// section headers, stat tiles, zebra tables, key-value rows, a simple bar
/// chart, and the baby book's cover/entry-card layouts. Content blocks
/// never split across a page break — each call measures its own height
/// first and starts a new page if it wouldn't fit.
final class BrandPDFCanvas {
    private let pageRect: CGRect
    private let margin: CGFloat
    private let headerHeight: CGFloat = 44
    private let footerHeight: CGFloat = 26
    private let contentWidth: CGFloat
    private let contentTop: CGFloat
    private let contentBottom: CGFloat

    private let documentTitle: String
    private let childName: String
    private let generatedText: String
    private let accent: UIColor

    private(set) var pageNumber = 0
    var totalPages: Int

    /// Content cursor — top-down distance from the page's top edge.
    private(set) var y: CGFloat = 0

    init(pageRect: CGRect, margin: CGFloat, documentTitle: String, childName: String, generatedText: String, accent: UIColor, totalPages: Int) {
        self.pageRect = pageRect
        self.margin = margin
        self.contentWidth = pageRect.width - margin * 2
        self.contentTop = margin + headerHeight
        self.contentBottom = pageRect.height - margin - footerHeight
        self.documentTitle = documentTitle
        self.childName = childName
        self.generatedText = generatedText
        self.accent = accent
        self.totalPages = totalPages
    }

    // MARK: Paging

    /// Starts a new PDF page. `chrome` is false only for the baby book's
    /// full-bleed cover, which draws its own background instead of the
    /// standard header/footer.
    func beginPage(context: UIGraphicsPDFRendererContext, chrome: Bool = true) {
        context.beginPage()
        pageNumber += 1
        y = contentTop
        if chrome {
            drawHeader()
            drawFooter()
        } else {
            y = 0
        }
    }

    func ensureSpace(_ height: CGFloat, context: UIGraphicsPDFRendererContext) {
        if y + height > contentBottom {
            beginPage(context: context)
        }
    }

    // MARK: Chrome

    private func drawHeader() {
        let logoSize: CGFloat = 24
        BrightDoorLogoMark.draw(in: CGRect(x: margin, y: margin, width: logoSize, height: logoSize))

        let textX = margin + logoSize + 10
        drawLine("BrightDoor", font: BrandPDF.Font.wordmark, color: BrandPDF.slate, in: CGRect(x: textX, y: margin, width: contentWidth - logoSize - 10 - 140, height: 15))
        drawLine(documentTitle, font: BrandPDF.Font.caption, color: BrandPDF.slateMuted, in: CGRect(x: textX, y: margin + 16, width: contentWidth - logoSize - 10 - 140, height: 12))

        drawLine(childName, font: BrandPDF.sans(9.5, weight: .bold), color: accent, in: CGRect(x: pageRect.width - margin - 140, y: margin + 5, width: 140, height: 14), alignment: .right)

        let ruleY = margin + headerHeight - 8
        drawRule(y: ruleY)
    }

    private func drawFooter() {
        let ruleY = pageRect.height - margin - footerHeight + 9
        drawRule(y: ruleY)

        let textY = pageRect.height - margin - footerHeight + 14
        let left = "BrightDoor  ·  \(childName)  ·  \(generatedText)"
        drawLine(left, font: BrandPDF.Font.footer, color: BrandPDF.slateFaint, in: CGRect(x: margin, y: textY, width: contentWidth / 2, height: 12))
        let right = "Page \(pageNumber) of \(totalPages)"
        drawLine(right, font: BrandPDF.Font.footer, color: BrandPDF.slateFaint, in: CGRect(x: margin + contentWidth / 2, y: textY, width: contentWidth / 2, height: 12), alignment: .right)
    }

    private func drawRule(y ruleY: CGFloat, from x0: CGFloat? = nil) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x0 ?? margin, y: ruleY))
        path.addLine(to: CGPoint(x: pageRect.width - margin, y: ruleY))
        path.lineWidth = 0.75
        BrandPDF.hairline.setStroke()
        path.stroke()
    }

    // MARK: Text primitives

    private func drawLine(_ text: String, font: UIFont, color: UIColor, in rect: CGRect, alignment: NSTextAlignment = .left) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }

    private func trackedUppercase(_ text: String, font: UIFont, color: UIColor, kerning: CGFloat = 0.5) -> [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: color, .kern: kerning]
    }

    private func wrappedHeight(_ text: String, font: UIFont, width: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let bounds = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: [.font: font],
            context: nil
        )
        return ceil(bounds.height)
    }

    private func drawWrapped(_ text: String, font: UIFont, color: UIColor, in rect: CGRect) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin], attributes: attrs, context: nil)
    }

    /// A wrapped block of body text, advancing the cursor. Used for titles,
    /// captions, and free-form notes.
    func text(_ s: String, font: UIFont, color: UIColor = BrandPDF.slate, spacing: CGFloat = 4, context: UIGraphicsPDFRendererContext) {
        guard !s.isEmpty else { return }
        let height = wrappedHeight(s, font: font, width: contentWidth)
        ensureSpace(height + spacing, context: context)
        drawWrapped(s, font: font, color: color, in: CGRect(x: margin, y: y, width: contentWidth, height: height))
        y += height + spacing
    }

    /// A sage marker + small-caps-style label + thin rule, used to open
    /// every report section and every baby book chapter.
    func sectionHeader(_ title: String, accent sectionAccent: UIColor = BrandPDF.sage, context: UIGraphicsPDFRendererContext) {
        ensureSpace(24, context: context)
        let markerWidth: CGFloat = 3.2
        sectionAccent.setFill()
        UIBezierPath(rect: CGRect(x: margin, y: y, width: markerWidth, height: 11)).fill()

        let attrs = trackedUppercase(title.uppercased(), font: BrandPDF.Font.sectionLabel, color: BrandPDF.slate, kerning: 0.6)
        (title.uppercased() as NSString).draw(at: CGPoint(x: margin + markerWidth + 7, y: y - 1), withAttributes: attrs)

        drawRule(y: y + 17, from: margin + markerWidth + 7)
        y += 24
    }

    // MARK: Stat tiles

    /// A responsive grid of accent-tinted stat tiles (value + label), used
    /// for the pediatrician report's at-a-glance summary row.
    func statTiles(_ tiles: [BrandPDFStat], columns: Int = 3, context: UIGraphicsPDFRendererContext) {
        guard !tiles.isEmpty else { return }
        let gap: CGFloat = 10
        let tileWidth = (contentWidth - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let tileHeight: CGFloat = 54
        let rows = Int(ceil(Double(tiles.count) / Double(columns)))
        ensureSpace(tileHeight * CGFloat(rows) + gap * CGFloat(rows - 1), context: context)

        for (index, tile) in tiles.enumerated() {
            let col = index % columns
            let row = index / columns
            let tx = margin + CGFloat(col) * (tileWidth + gap)
            let ty = y + CGFloat(row) * (tileHeight + gap)
            let tileRect = CGRect(x: tx, y: ty, width: tileWidth, height: tileHeight)

            BrandPDF.tint(tile.accent, 0.12).setFill()
            UIBezierPath(roundedRect: tileRect, cornerRadius: 11).fill()
            tile.accent.setFill()
            UIBezierPath(rect: CGRect(x: tx, y: ty, width: 3, height: tileHeight)).fill()

            drawLine(tile.value, font: BrandPDF.Font.tileValue, color: BrandPDF.slate, in: CGRect(x: tx + 14, y: ty + 10, width: tileWidth - 20, height: 24))
            let labelAttrs = trackedUppercase(tile.label.uppercased(), font: BrandPDF.Font.tileLabel, color: BrandPDF.slateMuted, kerning: 0.3)
            (tile.label.uppercased() as NSString).draw(
                with: CGRect(x: tx + 14, y: ty + 36, width: tileWidth - 20, height: 16),
                options: [.usesLineFragmentOrigin],
                attributes: labelAttrs,
                context: nil
            )
        }
        y += tileHeight * CGFloat(rows) + gap * CGFloat(rows - 1) + 14
    }

    // MARK: Tables

    /// A zebra-striped table with a cream header row; never splits a row
    /// across a page break (a new page repeats the header). `colFractions`
    /// must sum to roughly 1.
    func table(headers: [String], rows: [[String]], colFractions: [CGFloat], accent rowAccent: UIColor = BrandPDF.sage, emptyText: String, context: UIGraphicsPDFRendererContext) {
        let headerHeight: CGFloat = 20
        let minRowHeight: CGFloat = 18
        var xs: [CGFloat] = [margin]
        let widths = colFractions.map { contentWidth * $0 }
        for w in widths.dropLast() { xs.append(xs.last! + w) }

        func drawHeaderRow() {
            BrandPDF.cream.setFill()
            UIBezierPath(rect: CGRect(x: margin, y: y, width: contentWidth, height: headerHeight)).fill()
            for (x, (w, title)) in zip(xs, zip(widths, headers)) {
                let attrs = trackedUppercase(title.uppercased(), font: BrandPDF.Font.tableHeader, color: BrandPDF.slate, kerning: 0.4)
                (title.uppercased() as NSString).draw(at: CGPoint(x: x + 8, y: y + 5), withAttributes: attrs)
            }
            y += headerHeight
        }

        guard !rows.isEmpty else {
            ensureSpace(headerHeight + minRowHeight + 14, context: context)
            drawHeaderRow()
            drawLine(emptyText, font: BrandPDF.Font.caption, color: BrandPDF.slateMuted, in: CGRect(x: margin + 8, y: y + 4, width: contentWidth - 16, height: 14))
            y += minRowHeight + 10
            return
        }

        ensureSpace(headerHeight + minRowHeight, context: context)
        drawHeaderRow()

        for (index, row) in rows.enumerated() {
            let cellHeights = zip(row, widths).map { cell, width in wrappedHeight(cell, font: BrandPDF.Font.tableBody, width: width - 16) }
            let rowHeight = max(minRowHeight, (cellHeights.max() ?? 0) + 8)
            if y + rowHeight > contentBottom {
                beginPage(context: context)
                drawHeaderRow()
            }
            if index % 2 == 1 {
                BrandPDF.tint(rowAccent, 0.07).setFill()
                UIBezierPath(rect: CGRect(x: margin, y: y, width: contentWidth, height: rowHeight)).fill()
            }
            for (x, (w, value)) in zip(xs, zip(widths, row)) {
                drawWrapped(value, font: BrandPDF.Font.tableBody, color: BrandPDF.slate, in: CGRect(x: x + 8, y: y + 4, width: w - 16, height: rowHeight - 4))
            }
            y += rowHeight
        }
        drawRule(y: y)
        y += 14
    }

    // MARK: Key-value rows

    /// Label/value pairs where the value may wrap onto multiple lines
    /// (used for the feeding/diaper narrative summary).
    func keyValueRows(_ pairs: [(label: String, value: String)], context: UIGraphicsPDFRendererContext) {
        guard !pairs.isEmpty else { return }
        let labelWidth = contentWidth * 0.3
        let valueWidth = contentWidth - labelWidth
        for pair in pairs {
            let height = max(16, wrappedHeight(pair.value, font: BrandPDF.Font.kvValue, width: valueWidth))
            ensureSpace(height, context: context)
            let labelAttrs = trackedUppercase(pair.label.uppercased(), font: BrandPDF.Font.kvLabel, color: BrandPDF.slateMuted, kerning: 0.3)
            (pair.label.uppercased() as NSString).draw(at: CGPoint(x: margin, y: y + 1), withAttributes: labelAttrs)
            drawWrapped(pair.value, font: BrandPDF.Font.kvValue, color: BrandPDF.slate, in: CGRect(x: margin + labelWidth, y: y, width: valueWidth, height: height))
            y += height + 6
        }
        y += 4
    }

    // MARK: Bar chart

    /// A compact horizontal bar chart in accent tints — one labeled row per
    /// category, value at the end of each bar. Used for the feed/diaper
    /// type breakdowns, the only numeric series the pediatrician report
    /// already has. Never splits across a page break.
    func barChart(title: String, bars: [BrandPDFBar], context: UIGraphicsPDFRendererContext) {
        guard !bars.isEmpty else { return }
        let titleBlock: CGFloat = 18
        let rowHeight: CGFloat = 12
        let rowGap: CGFloat = 8
        let totalHeight = titleBlock + CGFloat(bars.count) * rowHeight + CGFloat(bars.count - 1) * rowGap + 18
        ensureSpace(totalHeight, context: context)

        let titleAttrs = trackedUppercase(title.uppercased(), font: BrandPDF.sans(8.6, weight: .bold), color: BrandPDF.slateMuted, kerning: 0.4)
        (title.uppercased() as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: titleAttrs)
        y += titleBlock

        let labelWidth: CGFloat = 70
        let valueWidth: CGFloat = 44
        let trackX = margin + labelWidth
        let trackWidth = contentWidth - labelWidth - valueWidth
        let maxValue = max(bars.map(\.value).max() ?? 1, 1)

        for bar in bars {
            drawLine(bar.label, font: BrandPDF.Font.tableBody, color: BrandPDF.slate, in: CGRect(x: margin, y: y - 1, width: labelWidth - 8, height: 14))

            let trackRect = CGRect(x: trackX, y: y, width: trackWidth, height: rowHeight)
            BrandPDF.tint(bar.accent, 0.14).setFill()
            UIBezierPath(roundedRect: trackRect, cornerRadius: rowHeight / 2).fill()
            if bar.value > 0 {
                let fillWidth = max(trackWidth * CGFloat(bar.value / maxValue), rowHeight)
                bar.accent.setFill()
                UIBezierPath(roundedRect: CGRect(x: trackX, y: y, width: fillWidth, height: rowHeight), cornerRadius: rowHeight / 2).fill()
            }

            let valueText = bar.value == bar.value.rounded() ? String(Int(bar.value)) : String(format: "%.1f", bar.value)
            drawLine(valueText, font: BrandPDF.Font.chartValue, color: BrandPDF.slate, in: CGRect(x: trackX + trackWidth, y: y - 1, width: valueWidth, height: 14), alignment: .right)
            y += rowHeight + rowGap
        }
        y += 18 - rowGap
    }

    // MARK: Baby book — cover

    /// Full-bleed cover: cream background, large logo mark, child name in
    /// large serif, birth date, a small ornament, and a hills motif echoing
    /// the icon along the bottom. Call with `beginPage(chrome: false)`.
    func babyBookCover(kidName: String, bornText: String?, metaText: String?, generatedText footerText: String) {
        BrandPDF.cream.setFill()
        UIBezierPath(rect: pageRect).fill()

        let logoSize: CGFloat = 140
        let logoRect = CGRect(x: (pageRect.width - logoSize) / 2, y: 112, width: logoSize, height: logoSize)
        BrightDoorLogoMark.draw(in: logoRect)

        let style = NSMutableParagraphStyle()
        style.alignment = .center

        var cursorY = logoRect.maxY + 28
        let titleAttrs: [NSAttributedString.Key: Any] = [.font: BrandPDF.Font.coverTitle, .foregroundColor: BrandPDF.slate, .paragraphStyle: style]
        ("\(kidName)’s Baby Book" as NSString).draw(in: CGRect(x: margin, y: cursorY, width: contentWidth, height: 48), withAttributes: titleAttrs)
        cursorY += 52

        if let bornText {
            let attrs: [NSAttributedString.Key: Any] = [.font: BrandPDF.Font.coverSubtitle, .foregroundColor: BrandPDF.slateMuted, .paragraphStyle: style]
            (bornText as NSString).draw(in: CGRect(x: margin, y: cursorY, width: contentWidth, height: 16), withAttributes: attrs)
            cursorY += 24
        }

        if let metaText {
            let attrs = trackedUppercase(metaText.uppercased(), font: BrandPDF.Font.coverMeta, color: BrandPDF.terracotta, kerning: 0.6)
            var mutableAttrs = attrs
            mutableAttrs[.paragraphStyle] = style
            (metaText.uppercased() as NSString).draw(in: CGRect(x: margin, y: cursorY, width: contentWidth, height: 14), withAttributes: mutableAttrs)
            cursorY += 20
        }

        let ornamentY = cursorY + 36
        let ruleHalf: CGFloat = 46
        let centerX = pageRect.width / 2
        let left = UIBezierPath()
        left.move(to: CGPoint(x: centerX - ruleHalf, y: ornamentY))
        left.addLine(to: CGPoint(x: centerX - 10, y: ornamentY))
        let right = UIBezierPath()
        right.move(to: CGPoint(x: centerX + 10, y: ornamentY))
        right.addLine(to: CGPoint(x: centerX + ruleHalf, y: ornamentY))
        BrandPDF.tint(BrandPDF.sage, 0.55).setStroke()
        left.lineWidth = 1
        right.lineWidth = 1
        left.stroke()
        right.stroke()
        BrandPDF.amber.setFill()
        UIBezierPath(arcCenter: CGPoint(x: centerX, y: ornamentY), radius: 3.2, startAngle: 0, endAngle: .pi * 2, clockwise: true).fill()

        let footerAttrs: [NSAttributedString.Key: Any] = [.font: BrandPDF.Font.caption, .foregroundColor: BrandPDF.slateFaint, .paragraphStyle: style]
        (footerText as NSString).draw(in: CGRect(x: margin, y: pageRect.height - 78, width: contentWidth, height: 14), withAttributes: footerAttrs)

        let bandHeight: CGFloat = 250
        BrightDoorLogoMark.drawHillBand(in: CGRect(x: 0, y: pageRect.height - bandHeight, width: pageRect.width, height: bandHeight))
    }

    /// A single milestone/memory timeline entry: tinted card, accent bar,
    /// date/age meta, title, note, and an optional photo thumbnail.
    func entryCard(dateLabel: String, ageLabel: String?, title: String, note: String, photo: UIImage?, accent cardAccent: UIColor, context: UIGraphicsPDFRendererContext) {
        let cardPadding: CGFloat = 14
        let metaBlock: CGFloat = 18 // meta line height + gap before title
        let titleGap: CGFloat = 6 // gap after title, before note (or card bottom)
        let photoSide: CGFloat = 60
        let hasPhoto = photo != nil
        let textWidth = contentWidth - 32 - (hasPhoto ? photoSide + 16 : 0)
        // Title and note are both free text (e.g. a milestone's "What
        // happened" value), so both measure their real wrapped height
        // rather than assuming a single line — a long title must not
        // overflow the card or collide with the note below it.
        let titleHeight = max(16, wrappedHeight(title, font: BrandPDF.Font.entryTitle, width: textWidth))
        let noteHeight = note.isEmpty ? 0 : wrappedHeight(note, font: BrandPDF.Font.body, width: textWidth)

        var cardHeight = cardPadding + metaBlock + titleHeight + titleGap + noteHeight + cardPadding
        if hasPhoto { cardHeight = max(cardHeight, cardPadding + photoSide + cardPadding) }

        ensureSpace(cardHeight + 12, context: context)
        let top = y
        let cardRect = CGRect(x: margin, y: top, width: contentWidth, height: cardHeight)
        BrandPDF.tint(cardAccent, 0.07).setFill()
        UIBezierPath(roundedRect: cardRect, cornerRadius: 10).fill()
        cardAccent.setFill()
        UIBezierPath(rect: CGRect(x: margin, y: top, width: 3, height: cardHeight)).fill()

        let tx = margin + 16
        var ty = top + cardPadding

        var meta = dateLabel.uppercased()
        if let ageLabel { meta += "   ·   \(ageLabel.uppercased())" }
        let metaAttrs = trackedUppercase(meta, font: BrandPDF.Font.entryMeta, color: BrandPDF.slateMuted, kerning: 0.3)
        (meta as NSString).draw(at: CGPoint(x: tx, y: ty), withAttributes: metaAttrs)
        ty += metaBlock

        drawWrapped(title, font: BrandPDF.Font.entryTitle, color: BrandPDF.slate, in: CGRect(x: tx, y: ty, width: textWidth, height: titleHeight))
        ty += titleHeight + titleGap

        if !note.isEmpty {
            drawWrapped(note, font: BrandPDF.Font.body, color: BrandPDF.slate, in: CGRect(x: tx, y: ty, width: textWidth, height: noteHeight))
        }

        if let photo {
            let photoRect = CGRect(x: cardRect.maxX - 16 - photoSide, y: top + 14, width: photoSide, height: photoSide)
            let clip = UIBezierPath(roundedRect: photoRect, cornerRadius: 8)
            UIGraphicsGetCurrentContext()?.saveGState()
            clip.addClip()
            let imageSize = photo.size
            let coverScale = max(photoRect.width / imageSize.width, photoRect.height / imageSize.height)
            let drawSize = CGSize(width: imageSize.width * coverScale, height: imageSize.height * coverScale)
            let drawOrigin = CGPoint(x: photoRect.midX - drawSize.width / 2, y: photoRect.midY - drawSize.height / 2)
            photo.draw(in: CGRect(origin: drawOrigin, size: drawSize))
            UIGraphicsGetCurrentContext()?.restoreGState()
        }

        y = top + cardHeight + 12
    }

    // MARK: Two-pass rendering

    /// Renders `build` twice — once discarded, just to count pages, then
    /// again with the true total known — so the footer can show an
    /// accurate "Page X of Y" on every page.
    static func renderTwoPass(
        pageRect: CGRect,
        margin: CGFloat,
        documentTitle: String,
        childName: String,
        generatedText: String,
        accent: UIColor,
        firstPageChrome: Bool = true,
        build: (BrandPDFCanvas, UIGraphicsPDFRendererContext) -> Void
    ) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        var measuredPages = 1
        _ = renderer.pdfData { rendererContext in
            let probe = BrandPDFCanvas(pageRect: pageRect, margin: margin, documentTitle: documentTitle, childName: childName, generatedText: generatedText, accent: accent, totalPages: 1)
            probe.beginPage(context: rendererContext, chrome: firstPageChrome)
            build(probe, rendererContext)
            measuredPages = probe.pageNumber
        }
        // A fresh renderer for the real pass: reusing the measuring
        // renderer for a second `pdfData` call is not something UIKit
        // documents as supported, and the scenario tests saw empty output.
        let finalRenderer = UIGraphicsPDFRenderer(bounds: pageRect)
        return finalRenderer.pdfData { rendererContext in
            let canvas = BrandPDFCanvas(pageRect: pageRect, margin: margin, documentTitle: documentTitle, childName: childName, generatedText: generatedText, accent: accent, totalPages: measuredPages)
            canvas.beginPage(context: rendererContext, chrome: firstPageChrome)
            build(canvas, rendererContext)
        }
    }
}
