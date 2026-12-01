import AppKit

/// One annotation, stored in image-point coordinates (top-left origin).
/// Rendering scales this space up to pixels at export time, so annotations
/// stay resolution-independent.
struct Annotation {
    enum Kind {
        case arrow, box, text
    }

    var kind: Kind
    var start: CGPoint
    var end: CGPoint
    var color: NSColor
    var lineWidth: CGFloat
    var text: String = ""
    var fontSize: CGFloat = 24

    var boundingRect: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }
}

enum AnnotationDrawing {
    static func draw(_ annotation: Annotation) {
        annotation.color.setStroke()
        annotation.color.setFill()

        switch annotation.kind {
        case .box:
            let path = NSBezierPath(rect: annotation.boundingRect)
            path.lineWidth = annotation.lineWidth
            path.stroke()

        case .arrow:
            drawArrow(from: annotation.start, to: annotation.end,
                      lineWidth: annotation.lineWidth, color: annotation.color)

        case .text:
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: annotation.fontSize, weight: .semibold),
                .foregroundColor: annotation.color,
            ]
            (annotation.text as NSString).draw(at: annotation.start, withAttributes: attrs)
        }
    }

    static func drawArrow(from start: CGPoint, to end: CGPoint, lineWidth: CGFloat, color: NSColor) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 1 else { return }

        let shaft = NSBezierPath()
        shaft.move(to: start)
        shaft.line(to: end)
        shaft.lineWidth = lineWidth
        shaft.lineCapStyle = .round
        color.setStroke()
        shaft.stroke()

        let angle = atan2(dy, dx)
        let headLength = min(8 + lineWidth * 3.5, length * 0.6)
        let headAngle = CGFloat.pi / 7
        let p1 = CGPoint(x: end.x - headLength * cos(angle - headAngle),
                         y: end.y - headLength * sin(angle - headAngle))
        let p2 = CGPoint(x: end.x - headLength * cos(angle + headAngle),
                         y: end.y - headLength * sin(angle + headAngle))

        let head = NSBezierPath()
        head.move(to: p1)
        head.line(to: end)
        head.line(to: p2)
        head.close()
        color.setFill()
        head.fill()
    }

    /// Shift-drag constraint: square boxes, 45°-increment arrows.
    static func constrain(end: CGPoint, from start: CGPoint, kind: Annotation.Kind) -> CGPoint {
        switch kind {
        case .box:
            let size = max(abs(end.x - start.x), abs(end.y - start.y))
            return CGPoint(x: start.x + (end.x >= start.x ? size : -size),
                           y: start.y + (end.y >= start.y ? size : -size))
        case .arrow:
            let dx = end.x - start.x
            let dy = end.y - start.y
            let length = hypot(dx, dy)
            guard length > 0 else { return end }
            let snapped = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
            return CGPoint(x: start.x + length * cos(snapped), y: start.y + length * sin(snapped))
        case .text:
            return end
        }
    }
}
