import AppKit

/// Шаблон сохраняет системный цвет кнопки, в том числе при выделении меню.
struct MenuBarTimerArtwork {
    private enum Metrics {
        static let pointSize: CGFloat = 14
        static let markerSize: CGFloat = 6
        static let countdownSize: CGFloat = 12
        static let spacing: CGFloat = 4
        static let elapsedOpacity: CGFloat = 0.45
    }

    @MainActor
    func image(for display: MenuBarTimerDisplay) -> NSImage? {
        guard let symbol = Self.symbol("timer", size: Metrics.pointSize) else { return nil }
        let marker = display.marker.flatMap { Self.symbol($0, size: Metrics.markerSize) }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: Metrics.countdownSize, weight: .regular),
            .foregroundColor: NSColor.black,
        ]
        let countdown = display.countdown.map { NSAttributedString(string: $0, attributes: attributes) }
        let sample = display.countdownWidthSample.map { NSAttributedString(string: $0, attributes: attributes) }
        let textWidth = ceil(sample?.size().width ?? 0)
        let size = NSSize(
            width: symbol.size.width + (countdown == nil ? 0 : Metrics.spacing + textWidth),
            height: ceil(max(symbol.size.height, countdown?.size().height ?? 0))
        )
        let image = NSImage(size: size, flipped: false) { rect in
            let frame = NSRect(
                x: rect.minX, y: rect.midY - symbol.size.height / 2,
                width: symbol.size.width, height: symbol.size.height)
            let ringDiameter = min(frame.width, frame.height)
            let center = NSPoint(x: frame.midX, y: frame.minY + ringDiameter / 2)
            Self.drawSymbol(symbol, in: frame, ringCenter: center, diameter: ringDiameter, progress: display.progress)
            if let marker {
                marker.draw(
                    in: NSRect(
                        x: center.x - marker.size.width / 2, y: center.y - marker.size.height / 2,
                        width: marker.size.width, height: marker.size.height))
            }
            if let countdown {
                countdown.draw(
                    at: NSPoint(x: rect.maxX - countdown.size().width, y: rect.midY - countdown.size().height / 2))
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func symbol(_ name: String, size: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular, scale: .medium))
    }

    private nonisolated static func drawSymbol(
        _ symbol: NSImage, in frame: NSRect, ringCenter: NSPoint, diameter: CGFloat, progress: Double
    ) {
        guard progress > 0, let context = NSGraphicsContext.current?.cgContext else {
            symbol.draw(in: frame)
            return
        }
        // Прозрачный слой сохраняет прозрачность центра и отделяет символ от фона строки меню.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.saveGState()
        symbol.draw(in: frame)
        context.clip(to: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: diameter))
        if progress < 1 {
            let sector = CGMutablePath()
            sector.move(to: ringCenter)
            sector.addArc(
                center: ringCenter, radius: frame.width + frame.height,
                startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi * CGFloat(progress), clockwise: true)
            sector.closeSubpath()
            context.addPath(sector)
            context.clip()
        }
        context.setBlendMode(.destinationOut)
        context.setFillColor(gray: 0, alpha: 1 - Metrics.elapsedOpacity)
        context.fill(frame)
        context.restoreGState()
        context.endTransparencyLayer()
    }
}
