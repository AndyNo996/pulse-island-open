import AppKit

// Single-color controls for systems without palette symbols. All coordinates
// use a 16-point grid with the origin at the top left, like IslandView.
enum LegacyIcons {
    static func draw(_ name: String, in rect: CGRect, size: CGFloat, color: NSColor) {
        guard let c = NSGraphicsContext.current?.cgContext, size > 0 else { return }
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: rect.midX - size / 2, y: rect.midY - size / 2)
        c.scaleBy(x: size / 16, y: size / 16)
        c.setStrokeColor(color.cgColor)
        c.setFillColor(color.cgColor)
        c.setLineWidth(1.9)
        c.setLineJoin(.round)
        c.setLineCap(.round)
        let path = CGMutablePath()
        func line(_ points: (CGFloat, CGFloat)...) {
            path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        }
        var mode: CGPathDrawingMode = .stroke
        switch name {
        case "chevron.left": line((11, 2), (5, 8), (11, 14))
        case "chevron.right": line((5, 2), (11, 8), (5, 14))
        case "chevron.up": line((1.5, 11), (8, 4.5), (14.5, 11))
        case "arrow.up.right":
            line((2, 14), (14, 2))
            line((3, 2), (14, 2), (14, 13))
        case "arrow.up.left.and.arrow.down.right":
            line((2, 2), (14, 14))
            line((2, 8), (2, 2), (8, 2))
            line((8, 14), (14, 14), (14, 8))
        case "display", "laptopcomputer":
            let laptop = name == "laptopcomputer"
            path.addRoundedRect(in: CGRect(x: 0, y: 2, width: 16, height: laptop ? 11 : 10),
                                cornerWidth: 1.5, cornerHeight: 1.5)
            if laptop { line((-1.5, 13), (17.5, 13)) }
            else { line((8, 12), (8, 15)); line((4, 15), (12, 15)) }
        case "lock":
            path.addArc(center: CGPoint(x: 8, y: 4.5), radius: 3.5, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
            line((4.5, 4.5), (4.5, 7))
            line((11.5, 4.5), (11.5, 7))
            path.addRoundedRect(in: CGRect(x: 2.5, y: 7, width: 11, height: 8), cornerWidth: 2, cornerHeight: 2)
        case "power":
            path.addArc(center: CGPoint(x: 8, y: 8.5), radius: 6.5, startAngle: -.pi / 3,
                        endAngle: 4 * .pi / 3, clockwise: false)
            line((8, 1), (8, 8))
        case "pin", "pin.fill":
            line((3, 1.5), (13, 1.5), (11, 4), (11, 7), (14, 10), (2, 10), (5, 7), (5, 4))
            path.closeSubpath()
            line((8, 10), (8, 15))
            if name == "pin.fill" { mode = .fillStroke }
        case "gearshape":
            for i in 0..<32 {
                let angle = CGFloat(i) * .pi / 16
                let radius: CGFloat = (i + 1) % 4 < 2 ? 7.4 : 5.7
                let p = CGPoint(x: 8 + cos(angle) * radius, y: 8 + sin(angle) * radius)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
            path.addEllipse(in: CGRect(x: 5.5, y: 5.5, width: 5, height: 5))
            c.setLineWidth(1.55)
        case "bell.fill":
            path.move(to: CGPoint(x: 1, y: 12.5))
            path.addCurve(to: CGPoint(x: 8, y: 1), control1: CGPoint(x: 5, y: 9), control2: CGPoint(x: 0, y: 1))
            path.addCurve(to: CGPoint(x: 15, y: 12.5), control1: CGPoint(x: 16, y: 1), control2: CGPoint(x: 11, y: 9))
            path.closeSubpath()
            path.addEllipse(in: CGRect(x: 6, y: 13.5, width: 4, height: 2.5))
            mode = .fill
        case "exclamationmark.triangle.fill":
            line((-1, 15), (8, 0), (17, 15))
            path.closeSubpath()
            path.addRoundedRect(in: CGRect(x: 7, y: 5, width: 2, height: 5.5), cornerWidth: 1, cornerHeight: 1)
            path.addEllipse(in: CGRect(x: 7, y: 11.5, width: 2, height: 2))
            mode = .eoFill
        default: return
        }
        c.addPath(path)
        c.drawPath(using: mode)
    }
}
