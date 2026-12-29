import AppKit
import TabuleCore

extension NSScreen {
    func previewGrid(sizes: [CGSize], previewSize: PreviewSize) -> Grid {
        let display = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        return Grid(sizes: sizes, screen: frame.size, previewSize: previewSize,
                    physicalSize: display.map { CGDisplayScreenSize($0) })
    }
}

@MainActor
struct Card {
    let info: WindowInfo
    let icon: NSImage?
    var preview: NSImage?
}

final class CardCanvas: NSView {
    override var isFlipped: Bool { true }
    override var needsPanelToBecomeKey: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var cards = [Card]()
    var grid = Grid(sizes: [], screen: CGSize(width: 1440, height: 900))
    var selected = 0
    var offset: CGFloat = 0
    var solid = false { didSet { refreshAppearance() } }
    private(set) lazy var palette = makePalette()
    var corner: CGFloat { min(48, grid.inset * 1.65) }
    var onPick: ((_ index: Int, _ commit: Bool) -> Void)?
    private var lastPointer: NSPoint?
    private var ignoreEventsBefore: TimeInterval = 0
    private var acceptsMomentum = false

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    private func makePalette() -> PanelPalette {
        let workspace = NSWorkspace.shared
        return PanelPalette(appearance: effectiveAppearance,
                            reduceTransparency: solid || workspace.accessibilityDisplayShouldReduceTransparency,
                            increaseContrast: workspace.accessibilityDisplayShouldIncreaseContrast)
    }

    @objc func refreshAppearance() {
        palette = makePalette()
        if let backdrop = superview as? NSVisualEffectView, backdrop.material != palette.material {
            backdrop.material = palette.material
        }
        needsDisplay = true
    }

    func select(_ index: Int) {
        selected = index
        offset = grid.scrollOffset(for: index, current: offset)
        // Ignore queued events and any stationary pointer over the newly revealed row.
        ignoreEventsBefore = ProcessInfo.processInfo.systemUptime
        lastPointer = window?.mouseLocationOutsideOfEventStream
        acceptsMomentum = false
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        guard event.timestamp >= ignoreEventsBefore, event.locationInWindow != lastPointer else { return }
        pick(at: event.locationInWindow, commit: false)
    }

    override func mouseDown(with event: NSEvent) {
        guard event.timestamp >= ignoreEventsBefore else { return }
        pick(at: event.locationInWindow, commit: true)
    }

    override func scrollWheel(with event: NSEvent) {
        guard !cards.isEmpty, event.timestamp >= ignoreEventsBefore,
              event.momentumPhase.isEmpty || acceptsMomentum else { return }
        let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 32)
        let next = grid.clampedOffset(offset - delta)
        guard next != offset else { return }
        acceptsMomentum = true
        offset = next
        needsDisplay = true
        pick(at: event.locationInWindow, commit: false)
    }

    private func pick(at location: NSPoint, commit: Bool) {
        lastPointer = location
        let point = convert(location, from: nil)
        guard let index = grid.index(at: point, offset: offset), cards.indices.contains(index),
              commit || index != selected else { return }
        // Keep a partially visible card under the pointer. Only keyboard navigation reveals a full row.
        selected = index
        needsDisplay = true
        onPick?(index, commit)
    }

    override func draw(_ dirtyRect: NSRect) {
        let surface = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.6, dy: 0.6),
                                   xRadius: corner, yRadius: corner)
        NSGraphicsContext.saveGraphicsState()
        surface.addClip()
        palette.surface.setFill()
        surface.fill()
        if grid.size.height > grid.viewport.height {
            NSBezierPath(rect: bounds.insetBy(dx: 0, dy: grid.inset)).addClip()
        }
        for (i, card) in cards.enumerated() {
            let frame = grid.frames[i].offsetBy(dx: 0, dy: -offset)
            if frame.intersects(dirtyRect) { drawCard(card, frame: frame, highlighted: i == selected) }
        }
        NSGraphicsContext.restoreGraphicsState()
        palette.border.setStroke()
        surface.lineWidth = 0.8
        surface.stroke()
    }

    private func image(_ image: NSImage?, inside rect: CGRect, opacity: CGFloat = 1) {
        guard let image, image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(rect.width / image.size.width, rect.height / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let target = CGRect(x: round(rect.midX - size.width / 2), y: round(rect.midY - size.height / 2),
                            width: round(size.width), height: round(size.height))
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: opacity,
                   respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    private func drawCard(_ card: Card, frame: CGRect, highlighted: Bool) {
        if highlighted {
            let path = NSBezierPath(roundedRect: frame.insetBy(dx: 1.5, dy: 1.5), xRadius: 16, yRadius: 16)
            palette.selection.setFill()
            path.fill()
            palette.outline.setStroke()
            path.lineWidth = 3
            path.stroke()
        }
        let x = frame.minX + 12, y = frame.minY + 12
        let icon = grid.resolvedSize.iconSize
        let font = grid.resolvedSize.fontSize
        let headerIcon = CGRect(x: x, y: y, width: icon, height: icon)
        image(card.icon, inside: headerIcon.insetBy(dx: -2.5, dy: -2.5))
        let state = card.info.minimized ? "minus.circle.fill" : card.info.hidden ? "eye.slash.fill" : nil
        let titleWidth = frame.width - 24 - icon - 5 - (state == nil ? 0 : 19)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: font, weight: .semibold),
            .foregroundColor: palette.foreground,
            .paragraphStyle: paragraph
        ]
        let line = card.info.title.components(separatedBy: .newlines).joined(separator: " ")
        let titleHeight = font + 5
        let title = CGRect(x: headerIcon.maxX + 5, y: floor(headerIcon.midY - titleHeight / 2),
                           width: max(0, titleWidth), height: titleHeight)
        (line as NSString).draw(in: title, withAttributes: attributes)
        if let state, let symbol = NSImage(systemSymbolName: state, accessibilityDescription: nil) {
            let colors = card.info.minimized ? [palette.surface.withAlphaComponent(1), palette.foreground]
                                             : [palette.foreground]
            let badge = symbol.withSymbolConfiguration(.init(paletteColors: colors))
            image(badge, inside: CGRect(x: frame.maxX - 28, y: headerIcon.midY - 8, width: 16, height: 16))
        }

        let preview = CGRect(x: x, y: headerIcon.maxY + 5, width: frame.width - 24, height: grid.previewHeight)
        if let thumbnail = card.preview {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 6
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowColor = palette.shadow
            shadow.set()
            // A small window should not be enlarged just because its title needs more space.
            let bounds = preview.insetBy(dx: max(0, preview.width - card.info.size.width) / 2,
                                         dy: max(0, preview.height - card.info.size.height) / 2)
            image(thumbnail, inside: bounds, opacity: card.info.minimized || card.info.hidden ? 0.8 : 1)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            // App icons are only placeholders for real windows whose images aren't available.
            let side = min(preview.width, preview.height) * 0.78
            image(card.icon, inside: CGRect(x: preview.midX - side / 2, y: preview.midY - side / 2,
                                            width: side, height: side))
        }
    }
}

@MainActor
final class SwitchPanel {
    let canvas = CardCanvas()
    var previewSize = UserDefaults.standard.previewSize
    private let window: NSPanel
    private let backdrop = NSVisualEffectView()
    private var screen: NSScreen?

    init() {
        // Deferred panels don't observe application appearance changes until first shown.
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.becomesKeyOnlyIfNeeded = true
        window.acceptsMouseMovedEvents = true
        window.animationBehavior = .none
        window.sharingType = .none
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.masksToBounds = true
        window.contentView = backdrop
        backdrop.addSubview(canvas)
        canvas.autoresizingMask = [.width, .height]
        canvas.refreshAppearance()
        NSWorkspace.shared.notificationCenter.addObserver(
            canvas, selector: #selector(CardCanvas.refreshAppearance),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        canvas.addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseMoved],
                                             owner: canvas, userInfo: nil))
    }

    func grid(for sizes: [CGSize]) -> Grid {
        let target = screen ?? NSScreen.main ?? NSScreen.screens.first
        return target?.previewGrid(sizes: sizes, previewSize: previewSize)
            ?? Grid(sizes: sizes, screen: CGSize(width: 1440, height: 900), previewSize: previewSize)
    }

    func show(_ cards: [Card], index: Int, newSession: Bool) {
        if newSession || screen == nil {
            screen = NSScreen.main ?? NSScreen.screens.first
            canvas.offset = 0
        }
        guard let screen else { return }
        let area = screen.frame
        let grid = grid(for: cards.map { $0.info.size })
        let frame = CGRect(x: round(area.midX - grid.viewport.width / 2),
                           y: round(area.midY - grid.viewport.height / 2),
                           width: grid.viewport.width, height: grid.viewport.height)
        if grid.resolvedSize != canvas.grid.resolvedSize { canvas.offset = 0 }
        canvas.cards = cards
        canvas.grid = grid
        backdrop.layer?.cornerRadius = canvas.corner
        window.setFrame(frame, display: false)
        canvas.frame = backdrop.bounds
        canvas.select(index)
        if !window.isVisible { window.orderFrontRegardless() }
    }

    func update(_ id: WindowKey, image: NSImage) {
        guard let index = canvas.cards.firstIndex(where: { $0.info.id == id }) else { return }
        canvas.cards[index].preview = image
        canvas.setNeedsDisplay(canvas.grid.frames[index].offsetBy(dx: 0, dy: -canvas.offset))
    }

    func hide() {
        window.orderOut(nil)
        canvas.cards.removeAll()
        screen = nil
    }
}
