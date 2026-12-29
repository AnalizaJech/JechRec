import SwiftUI
import AppKit

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

@MainActor
final class Overlays {
    private var countdown: NSPanel?
    private var controls: NSPanel?
    private var frame: NSPanel?

    private func panel<V: View>(_ view: V, size: NSSize) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: view)
        return panel
    }

    func showCountdown(_ number: Int) {
        hideCountdown()
        let view = Text("\(number)")
            .font(.system(size: 96, weight: .bold, design: .rounded))
            .frame(width: 180, height: 180)
            .glassEffect(.regular, in: .circle)
        let panel = panel(view, size: NSSize(width: 200, height: 200))
        panel.ignoresMouseEvents = true
        panel.center()
        panel.orderFrontRegardless()
        countdown = panel
    }

    func hideCountdown() {
        countdown?.orderOut(nil)
        countdown = nil
    }

    func showControls(model: RecorderModel) {
        hideControls()
        let size = NSSize(width: 320, height: 72)
        let panel = panel(ControlBar().environmentObject(model), size: size)
        panel.isMovableByWindowBackground = true
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - size.width / 2,
                                         y: screen.visibleFrame.minY + 24))
        }
        panel.orderFrontRegardless()
        controls = panel
    }

    func hideControls() {
        controls?.orderOut(nil)
        controls = nil
    }

    /// Marco rojo alrededor de lo que se está grabando (no sale en el video).
    func showFrame(_ region: CGRect) {
        hideFrame()
        let primary = NSScreen.screens.first?.frame.height ?? 0
        let rect = CGRect(x: region.minX, y: primary - region.maxY, width: region.width, height: region.height)
            .insetBy(dx: -3, dy: -3)
        let view = RoundedRectangle(cornerRadius: 10).strokeBorder(.red.opacity(0.8), lineWidth: 3)
        let panel = panel(view, size: rect.size)
        panel.ignoresMouseEvents = true
        panel.setFrame(rect, display: true)
        panel.orderFrontRegardless()
        frame = panel
    }

    func hideFrame() {
        frame?.orderOut(nil)
        frame = nil
    }
}

struct ControlBar: View {
    @EnvironmentObject var model: RecorderModel

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(model.phase == .paused ? Color.orange : .red).frame(width: 10, height: 10)
            Text(model.clock)
                .font(.title3.monospacedDigit().weight(.semibold))
                .frame(minWidth: 62, alignment: .leading)
            button(.camera, "web.camera")
            button(.pause, model.phase == .paused ? "play.fill" : "pause.fill")
            button(.record, "stop.fill").tint(.red)
        }
        .padding(.horizontal, 20)
        .frame(height: 56)
        .glassEffect(.regular, in: .capsule)
        .padding(8)
    }

    private func button(_ action: Action, _ symbol: String) -> some View {
        Button { model.perform(action) } label: {
            Image(systemName: symbol).frame(width: 18, height: 18)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .help(action.title)
        .accessibilityLabel(action.title)
    }
}

/// Selección de área arrastrando sobre la pantalla. Esc cancela.
@MainActor
final class AreaSelector {
    private var window: NSWindow?

    func select(on displayID: CGDirectDisplayID, ratio: CGFloat?, completion: @escaping (CGRect?) -> Void) {
        window?.orderOut(nil)
        guard let screen = NSScreen.screens.first(where: { $0.displayID == displayID }) ?? NSScreen.main
        else { return completion(nil) }
        let window = KeyableWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.setFrame(screen.frame, display: true)
        let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.ratio = ratio
        view.onFinish = { [weak self] rect in
            self?.window?.orderOut(nil)
            self?.window = nil
            completion(rect)
        }
        window.contentView = view
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        self.window = window
    }
}

final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

final class SelectionView: NSView {
    var onFinish: ((CGRect?) -> Void)?
    var ratio: CGFloat?
    private var origin: CGPoint?
    private var selection = CGRect.zero

    // Origen arriba a la izquierda, igual que sourceRect de ScreenCaptureKit
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with event: NSEvent) {
        origin = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin else { return }
        let point = convert(event.locationInWindow, from: nil)
        var width = abs(point.x - origin.x), height = abs(point.y - origin.y)
        if let ratio {
            // Mantiene la proporción sin salirse de la pantalla
            let maxWidth = point.x < origin.x ? origin.x : bounds.width - origin.x
            let maxHeight = point.y < origin.y ? origin.y : bounds.height - origin.y
            width = min(max(width, height * ratio), maxWidth, maxHeight * ratio)
            height = width / ratio
        }
        selection = CGRect(x: point.x < origin.x ? origin.x - width : origin.x,
                           y: point.y < origin.y ? origin.y - height : origin.y,
                           width: width, height: height).intersection(bounds).integral
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        onFinish?(selection.width >= 64 && selection.height >= 64 ? selection : nil)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onFinish?(nil) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let shade = NSBezierPath(rect: bounds)
        shade.append(NSBezierPath(rect: selection))
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.45).setFill()
        shade.fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        if selection.isEmpty {
            "Arrastra para elegir el área. Esc para cancelar."
                .draw(at: CGPoint(x: bounds.midX - 180, y: 80), withAttributes: attributes)
        } else {
            NSColor.white.setStroke()
            NSBezierPath(rect: selection).stroke()
            "\(Int(selection.width)) × \(Int(selection.height))"
                .draw(at: CGPoint(x: selection.minX + 8, y: selection.minY + 8), withAttributes: attributes)
        }
    }
}
