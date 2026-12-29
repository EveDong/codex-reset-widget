import AppKit

enum Ink {

    static func rgb(_ hex: Int, _ opacity: Double = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: opacity)
    }
    static let mint = rgb(WatchColor.quota.night), white = rgb(WatchColor.primary.night),
        muted = rgb(WatchColor.subtle.night), orange = rgb(WatchColor.forecast.night)

    static func font(_ size: CGFloat, _ weight: NSFont.Weight, rounded: Bool = false) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if rounded, let descriptor = base.fontDescriptor.withDesign(.rounded),
            let f = NSFont(descriptor: descriptor, size: size)
        {
            return f
        }
        return base
    }
    @discardableResult static func text(
        _ value: String, _ x: CGFloat, _ cy: CGFloat, _ size: CGFloat,
        _ weight: NSFont.Weight, _ color: NSColor, center: Bool = false,
        rounded: Bool = false, maxWidth: CGFloat = 999
    ) -> CGFloat {
        var fontSize = size
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font(fontSize, weight, rounded: rounded), .foregroundColor: color,
        ]
        var box = (value as NSString).size(withAttributes: attrs)
        while box.width > maxWidth && fontSize > 9 {
            fontSize -= 0.5
            attrs[.font] = font(fontSize, weight, rounded: rounded)
            box = (value as NSString).size(withAttributes: attrs)
        }
        (value as NSString).draw(
            at: NSPoint(x: x - (center ? box.width / 2 : 0), y: cy - box.height / 2), withAttributes: attrs)
        return box.width
    }

    static func symbol(_ name: String, _ rect: NSRect, _ color: NSColor, _ weight: NSFont.Weight = .semibold)
    {
        let config = NSImage.SymbolConfiguration(pointSize: rect.height, weight: weight)
            .applying(.init(paletteColors: [color]))
        guard
            let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
        else { return }
        let f = min(rect.width / icon.size.width, rect.height / icon.size.height)
        let w = icon.size.width * f
        let h = icon.size.height * f
        icon.draw(
            in: NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h), from: .zero,
            operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    static func surface(_ bounds: NSRect, radius: CGFloat) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        p.addClip()
        NSGradient(starting: rgb(WatchColor.middle.night), ending: rgb(WatchColor.base.night))!.draw(
            in: bounds, angle: 58)
        let center = CGPoint(x: bounds.maxX * 0.91, y: 0)
        NSGradient(starting: rgb(0x23695F, 0.50), ending: rgb(0x225F5A, 0))!.draw(
            fromCenter: center, radius: 0, toCenter: center, radius: bounds.width * 0.72, options: [])
        NSGraphicsContext.restoreGraphicsState()
        rgb(0xCEFFF9, 0.21).setStroke()
        p.lineWidth = 1
        p.stroke()
    }

    static func mark(_ rect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: rect.minX, yBy: rect.minY)
        transform.scale(by: rect.width / 24)
        transform.concat()
        let path = NSBezierPath()
        path.appendArc(
            withCenter: NSPoint(x: 12, y: 12), radius: 10, startAngle: -45, endAngle: 267, clockwise: false)
        path.move(to: NSPoint(x: 8.5, y: 8))
        path.line(to: NSPoint(x: 12.5, y: 12))
        path.line(to: NSPoint(x: 8.5, y: 16))
        path.move(to: NSPoint(x: 14, y: 16))
        path.line(to: NSPoint(x: 17, y: 16))
        path.lineWidth = 2.25
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        mint.setStroke()
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}
