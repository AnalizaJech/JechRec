import SwiftUI
import AppKit
import AVFoundation

enum CameraShape: String, CaseIterable, Identifiable {
    case circle, rounded, square, wide, tall
    var id: String { rawValue }
    var title: String {
        switch self {
        case .circle: "Círculo"
        case .rounded: "Redondeado 4:3"
        case .square: "Cuadrado"
        case .wide: "Horizontal 16:9"
        case .tall: "Vertical 9:16"
        }
    }
    var aspect: CGFloat {
        switch self {
        case .circle, .square: 1
        case .rounded: 4.0 / 3
        case .wide: 16.0 / 9
        case .tall: 9.0 / 16
        }
    }
    func radius(for size: CGSize) -> CGFloat {
        self == .circle ? min(size.width, size.height) / 2 : min(size.width, size.height) * 0.12
    }
}

/// La cámara se mueve y redimensiona directamente sobre la pantalla.
@MainActor
final class CameraController: NSObject, ObservableObject {
    static let padding: CGFloat = 30   // espacio para la sombra

    @Published var enabled = false
    @Published var deviceID = Prefs.string("cam.device", "") {
        didSet { Prefs.set(deviceID, "cam.device"); if enabled { configure() } }
    }
    @Published var shape = CameraShape(rawValue: Prefs.string("cam.shape", "circle")) ?? .circle {
        didSet { Prefs.set(shape.rawValue, "cam.shape"); apply() }
    }
    @Published var full = false { didSet { apply() } }
    @Published var mirrored = Prefs.bool("cam.mirror", true) {
        didSet { Prefs.set(mirrored, "cam.mirror"); applyMirror() }
    }
    @Published var shadow = Prefs.bool("cam.shadow", true) {
        didSet { Prefs.set(shadow, "cam.shadow"); apply() }
    }

    // Posición y tamaño relativos a la zona grabada
    private var centerX = Prefs.store.object(forKey: "cam.x") as? Double ?? 0.85
    private var centerY = Prefs.store.object(forKey: "cam.y") as? Double ?? 0.22
    private var fraction = Prefs.store.object(forKey: "cam.h") as? Double ?? 0.3

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "jechrec.camera")
    private lazy var preview = AVCaptureVideoPreviewLayer(session: session)
    private var panel: NSPanel?
    private var region = CGRect.zero   // coordenadas Cocoa

    var windowID: CGWindowID? {
        guard enabled, let panel else { return nil }
        return CGWindowID(panel.windowNumber)
    }

    var devices: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                                         mediaType: .video, position: .unspecified).devices
    }

    func setEnabled(_ on: Bool) async -> Bool {
        if on {
            guard await AVCaptureDevice.requestAccess(for: .video) else { return false }
            enabled = true
            configure()
            show()
        } else {
            enabled = false
            panel?.orderOut(nil)
            queue.async { [session] in session.stopRunning() }
        }
        return true
    }

    /// Zona grabada en coordenadas globales (origen arriba a la izquierda).
    func place(in cgRegion: CGRect) {
        let primary = NSScreen.screens.first?.frame.height ?? 0
        region = CGRect(x: cgRegion.minX, y: primary - cgRegion.maxY,
                        width: cgRegion.width, height: cgRegion.height)
        apply()
    }

    func resetPlacement() {
        centerX = 0.85
        centerY = 0.22
        fraction = 0.3
        full = false
        apply()
    }

    /// Rectángulo visible de la cámara, sin el margen de la sombra.
    var visibleRect: CGRect {
        if full { return region }
        return fitted(CGPoint(x: region.minX + centerX * region.width, y: region.minY + centerY * region.height),
                      height: region.height * fraction)
    }

    private func fitted(_ center: CGPoint, height: CGFloat) -> CGRect {
        var h = min(max(height, 90), region.height)
        var w = h * shape.aspect
        if w > region.width { w = region.width; h = w / shape.aspect }
        let x = min(max(center.x - w / 2, region.minX), region.maxX - w)
        let y = min(max(center.y - h / 2, region.minY), region.maxY - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    func move(to rect: CGRect) {
        guard !full, !region.isEmpty else { return }
        store(fitted(CGPoint(x: rect.midX, y: rect.midY), height: rect.height))
    }

    func scale(by factor: CGFloat) {
        guard !full, !region.isEmpty else { return }
        let rect = visibleRect
        store(fitted(CGPoint(x: rect.midX, y: rect.midY), height: rect.height * factor))
    }

    private func store(_ rect: CGRect) {
        centerX = (rect.midX - region.minX) / region.width
        centerY = (rect.midY - region.minY) / region.height
        fraction = rect.height / region.height
        Prefs.set(centerX, "cam.x")
        Prefs.set(centerY, "cam.y")
        Prefs.set(fraction, "cam.h")
        apply()
    }

    private func configure() {
        let device = devices.first { $0.uniqueID == deviceID } ?? AVCaptureDevice.default(for: .video)
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else { return }
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
        if session.canAddInput(input) { session.addInput(input) }
        session.commitConfiguration()
        applyMirror()
        queue.async { [session] in if !session.isRunning { session.startRunning() } }
    }

    private func applyMirror() {
        guard let connection = preview.connection, connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = mirrored
    }

    private func show() {
        if panel == nil {
            let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.level = .statusBar
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            preview.videoGravity = .resizeAspectFill
            panel.contentView = BubbleView(camera: self, preview: preview)
            self.panel = panel
        }
        apply()
        panel?.orderFrontRegardless()
    }

    private func apply() {
        guard let panel, !region.isEmpty else { return }
        let pad = full ? 0 : Self.padding
        panel.setFrame(visibleRect.insetBy(dx: -pad, dy: -pad), display: true)
        panel.contentView?.needsLayout = true
    }
}

/// Arrastrar mueve; esquinas, pellizco o rueda cambian el tamaño; doble clic agranda.
final class BubbleView: NSView {
    private unowned let camera: CameraController
    private let preview: AVCaptureVideoPreviewLayer
    private let shadowLayer = CALayer()
    private let clip = CALayer()
    private let handle = NSImageView()
    private var startMouse = CGPoint.zero
    private var startRect = CGRect.zero
    private var corner: (x: CGFloat, y: CGFloat)?

    init(camera: CameraController, preview: AVCaptureVideoPreviewLayer) {
        self.camera = camera
        self.preview = preview
        super.init(frame: .zero)
        wantsLayer = true
        clip.masksToBounds = true
        clip.backgroundColor = NSColor.black.cgColor
        clip.cornerCurve = .continuous
        clip.addSublayer(preview)
        layer?.addSublayer(shadowLayer)
        layer?.addSublayer(clip)
        handle.image = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right.circle.fill",
                               accessibilityDescription: "Cambiar tamaño")
        handle.symbolConfiguration = .init(pointSize: 20, weight: .semibold)
        handle.contentTintColor = .white
        handle.isHidden = true
        addSubview(handle)
        handle.wantsLayer = true
        handle.layer?.zPosition = 10
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    private var content: CGRect {
        let pad = camera.full ? 0 : CameraController.padding
        return bounds.insetBy(dx: pad, dy: pad)
    }

    override func layout() {
        super.layout()
        let rect = content
        let radius = camera.full ? 0 : camera.shape.radius(for: rect.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clip.frame = rect
        clip.cornerRadius = radius
        preview.frame = clip.bounds
        shadowLayer.frame = bounds
        shadowLayer.shadowPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowRadius = 14
        shadowLayer.shadowOffset = CGSize(width: 0, height: -8)
        shadowLayer.shadowOpacity = camera.shadow && !camera.full ? 0.55 : 0
        CATransaction.commit()
        // En un círculo el control queda sobre el borde visible
        let inset = camera.shape == .circle ? rect.width * 0.12 : 8
        handle.frame = CGRect(x: rect.maxX - inset - 24, y: rect.minY + inset, width: 24, height: 24)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func mouseEntered(with event: NSEvent) { handle.isHidden = camera.full }
    override func mouseExited(with event: NSEvent) { handle.isHidden = true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { camera.full.toggle(); return }
        startMouse = NSEvent.mouseLocation
        startRect = camera.visibleRect
        let point = convert(event.locationInWindow, from: nil)
        let rect = content
        let zone = min(60, rect.width * 0.3, rect.height * 0.3)
        let nearX: CGFloat = point.x > rect.maxX - zone ? 1 : (point.x < rect.minX + zone ? -1 : 0)
        let nearY: CGFloat = point.y > rect.maxY - zone ? 1 : (point.y < rect.minY + zone ? -1 : 0)
        corner = nearX != 0 && nearY != 0 ? (nearX, nearY) : nil
    }

    override func mouseDragged(with event: NSEvent) {
        let now = NSEvent.mouseLocation
        let dx = now.x - startMouse.x, dy = now.y - startMouse.y
        guard let corner else {
            camera.move(to: startRect.offsetBy(dx: dx, dy: dy))
            return
        }
        let aspect = camera.shape.aspect
        let byWidth = corner.x * dx / aspect, byHeight = corner.y * dy
        let height = max(90, startRect.height + (abs(byWidth) > abs(byHeight) ? byWidth : byHeight))
        let width = height * aspect
        // La esquina opuesta queda fija
        camera.move(to: CGRect(x: corner.x > 0 ? startRect.minX : startRect.maxX - width,
                               y: corner.y > 0 ? startRect.minY : startRect.maxY - height,
                               width: width, height: height))
    }

    override func magnify(with event: NSEvent) { camera.scale(by: 1 + event.magnification) }

    override func scrollWheel(with event: NSEvent) {
        camera.scale(by: 1 + min(max(event.scrollingDeltaY, -20), 20) * 0.004)
    }
}
