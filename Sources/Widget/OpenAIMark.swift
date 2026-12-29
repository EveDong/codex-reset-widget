import SwiftUI

/// Six rotated strokes keep the OpenAI mark crisp at small widget sizes.
struct OpenAIMark: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 34
        var strand = Path()
        strand.move(to: CGPoint(x: 0, y: 5.55))
        strand.addLine(to: CGPoint(x: -10, y: -0.22))
        strand.addLine(to: CGPoint(x: -10, y: -8.6))
        strand.addArc(
            center: CGPoint(x: -2.9, y: -8.6), radius: 7.1,
            startAngle: .degrees(180), endAngle: .degrees(318), clockwise: false)
        var mark = Path()
        for turn in 0..<6 {
            let placement = CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .scaledBy(x: unit, y: unit)
                .rotated(by: CGFloat(turn) * .pi / 3)
            mark.addPath(strand, transform: placement)
        }
        return mark.strokedPath(StrokeStyle(lineWidth: unit * 2.25, lineCap: .round, lineJoin: .round))
    }
}
