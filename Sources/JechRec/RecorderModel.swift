import SwiftUI
import AppKit
import AVFoundation
import ScreenCaptureKit

enum Phase: Equatable {
    case idle, countdown, recording, paused, saving
    var isActive: Bool { self == .recording || self == .paused }
}

enum SourceMode: String, CaseIterable, Identifiable {
    case display, window, area
    var id: String { rawValue }
    var title: String {
        switch self {
        case .display: "Pantalla completa"
        case .window: "Ventana"
        case .area: "Área"
        }
    }
    var symbol: String {
        switch self {
        case .display: "display"
        case .window: "macwindow"
        case .area: "rectangle.dashed"
        }
    }
}

enum Container: String, CaseIterable, Identifiable {
    case mp4, mov
    var id: String { rawValue }
    var fileType: AVFileType { self == .mp4 ? .mp4 : .mov }
}

enum OutputSize: Int, CaseIterable, Identifiable {
    case native = 0, hd = 1080, qhd = 1440, uhd = 2160
    var id: Int { rawValue }
    var title: String { self == .native ? "Original" : self == .uhd ? "4K" : "\(rawValue)p" }
}

enum WindowPlace: CaseIterable, Identifiable {
    case current, fullScreen, other
    var id: Self { self }
    var title: String {
        switch self {
        case .current: "En este Espacio"
        case .fullScreen: "A pantalla completa en otro Espacio"
        case .other: "En otros Espacios u ocultas"
        }
    }
    var symbol: String {
        switch self {
        case .current: "macwindow"
        case .fullScreen: "arrow.up.left.and.arrow.down.right"
        case .other: "square.stack"
        }
    }
}

struct WindowChoice: Identifiable {
    let window: SCWindow
    let title: String
    let place: WindowPlace
    let image: NSImage?
    var id: CGWindowID { window.windowID }
}

/// Lo que se captura en un momento dado.
struct Target {
    let filter: SCContentFilter
    let sourceRect: CGRect   // relativo a la pantalla, en puntos
    let region: CGRect       // global, en puntos
    let windows: Set<CGWindowID>
}

@MainActor
final class RecorderModel: NSObject, ObservableObject {
    static let shared = RecorderModel()

    @Published var phase: Phase = .idle
    @Published var elapsed: TimeInterval = 0
    @Published var errorMessage: String?
    @Published var hasPermission = CGPreflightScreenCaptureAccess()

    @Published var mode: SourceMode = .display
    @Published var displays: [SCDisplay] = []
    @Published var displayID: CGDirectDisplayID = CGMainDisplayID()
    @Published var windowID: CGWindowID?
    @Published var windowName = ""
    @Published var area: CGRect?
    @Published var showWindowPicker = false
    @Published var choices: [WindowChoice] = []
    @Published var loadingWindows = false
    private var windowPID: pid_t?
    @Published var areaRatio = Prefs.int("areaRatio", 0) { didSet { Prefs.set(areaRatio, "areaRatio") } }

    @Published var systemAudio = Prefs.bool("systemAudio", true) { didSet { Prefs.set(systemAudio, "systemAudio") } }
    @Published var microphone = Prefs.bool("microphone", true) { didSet { Prefs.set(microphone, "microphone") } }
    @Published var micID = Prefs.string("micID", "") { didSet { Prefs.set(micID, "micID") } }
    @Published var showCursor = Prefs.bool("showCursor", true) { didSet { Prefs.set(showCursor, "showCursor") } }
    @Published var showClicks = Prefs.bool("showClicks", true) { didSet { Prefs.set(showClicks, "showClicks") } }
    @Published var fps = Prefs.int("fps", 60) { didSet { Prefs.set(fps, "fps") } }
    @Published var useHEVC = Prefs.bool("useHEVC", true) { didSet { Prefs.set(useHEVC, "useHEVC") } }
    @Published var canvas = OutputSize(rawValue: Prefs.int("canvas", 0)) ?? .native { didSet { Prefs.set(canvas.rawValue, "canvas") } }
    @Published var container = Container(rawValue: Prefs.string("container", "mp4")) ?? .mp4 {
        didSet { Prefs.set(container.rawValue, "container") }
    }
    @Published var countdownSeconds = Prefs.int("countdown", 3) { didSet { Prefs.set(countdownSeconds, "countdown") } }

    @Published var preview: NSImage?
    @Published var hideWhileRecording = Prefs.bool("hideApp", false) { didSet { Prefs.set(hideWhileRecording, "hideApp") } }
    @Published var filePrefix = Prefs.string("filePrefix", "Grabacion") { didSet { Prefs.set(filePrefix, "filePrefix") } }

    let library = Library()
    let camera = CameraController()
    private let overlays = Overlays()
    private let selector = AreaSelector()

    private var session: (filter: SCContentFilter, config: SCStreamConfiguration)?
    private var target: Target?
    private var current: SegmentRecorder?
    private var segments: [URL] = []
    private var workFolder: URL?
    private var countdownTask: Task<Void, Never>?
    private var updateTask: Task<Void, Never>?
    private var ticker: Timer?
    private var follower: Timer?
    private var accumulated: TimeInterval = 0
    private var segmentStart: Date?
    private var busy = false

    var clock: String {
        let s = Int(elapsed)
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%02d:%02d", s / 60, s % 60)
    }

    // El título cambia según la sección, por eso se identifica por tipo de ventana
    private var mainWindows: [NSWindow] {
        NSApp.windows.filter { !($0 is NSPanel) && $0.level == .normal && $0.styleMask.contains(.titled) }
    }

    var microphones: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external],
                                         mediaType: .audio, position: .unspecified).devices
    }

    // MARK: Acciones (atajos, menú y barra flotante)

    func perform(_ action: Action) {
        // La fuente se elige antes de grabar, no durante
        if [.screen, .window, .area].contains(action), phase != .idle {
            NSSound.beep()
            return
        }
        switch action {
        case .record: toggleRecording()
        case .pause: togglePause()
        case .screen: selectScreen()
        case .window: Task { await openWindowPicker() }
        case .area: pickArea()
        case .camera: toggleCamera()
        }
    }

    func requestPermission() {
        if !CGRequestScreenCaptureAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func refresh() async {
        hasPermission = CGPreflightScreenCaptureAccess()
        library.reload()
        guard hasPermission else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            displays = content.displays
            if !displays.contains(where: { $0.displayID == displayID }), let first = displays.first {
                displayID = first.displayID
            }
            sourceChanged()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectScreen() {
        // Usa la pantalla donde está el puntero
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
            displayID = screen.displayID
        }
        mode = .display
        sourceChanged()
    }

    func selectWindow(_ choice: WindowChoice) {
        windowID = choice.id
        windowPID = choice.window.owningApplication?.processID
        windowName = choice.title
        mode = .window
        showWindowPicker = false
        Task {
            await revealWindow()
            sourceChanged()
        }
    }

    /// Si la ventana está en otro Espacio, activa su app para que macOS cambie a él.
    private func revealWindow() async {
        guard let windowID, !isOnScreen(windowID),
              let pid = windowPID, let app = NSRunningApplication(processIdentifier: pid) else { return }
        NSApp.yieldActivation(to: app)
        app.activate()
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(100))
            if isOnScreen(windowID) { break }
        }
        // Deja terminar la animación del cambio de Espacio
        try? await Task.sleep(for: .milliseconds(500))
    }

    private func isOnScreen(_ id: CGWindowID) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowNumber as String] as? Int == Int(id) }
    }

    func openWindowPicker() async {
        guard CGPreflightScreenCaptureAccess() else { return requestPermission() }
        guard !loadingWindows else { return }
        NSApp.activate(ignoringOtherApps: true)
        mainWindows.forEach { $0.makeKeyAndOrderFront(nil) }
        choices = []
        showWindowPicker = true
        loadingWindows = true
        defer { loadingWindows = false }
        // false: incluye las ventanas de todos los Espacios, también las de pantalla completa
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        let mine = Set(mainWindows.map { CGWindowID($0.windowNumber) })

        for window in content.windows {
            guard window.windowLayer == 0, window.frame.width > 300, window.frame.height > 200,
                  let owner = window.owningApplication,
                  owner.processID != me || mine.contains(window.windowID),
                  // Descarta procesos en segundo plano
                  NSRunningApplication(processIdentifier: owner.processID)?.activationPolicy == .regular
            else { continue }
            let name = window.title ?? ""
            // Las ventanas fuera de pantalla sin título suelen ser auxiliares invisibles
            if !window.isOnScreen && name.isEmpty { continue }

            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            config.width = 440
            config.height = max(2, Int(440 * window.frame.height / window.frame.width))
            let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            if image == nil && !window.isOnScreen { continue }

            let fills = content.displays.contains {
                window.frame.width >= $0.frame.width && window.frame.height >= $0.frame.height - 80
            }
            choices.append(WindowChoice(
                window: window,
                title: name.isEmpty ? owner.applicationName : "\(owner.applicationName): \(name)",
                place: window.isOnScreen ? .current : (fills ? .fullScreen : .other),
                image: image.map { NSImage(cgImage: $0, size: .zero) }))
        }
    }

    func pickArea() {
        let mouse = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        let id = mouse?.displayID ?? displayID
        let ratios: [CGFloat?] = [nil, 16.0 / 9, 9.0 / 16, 1]
        selector.select(on: id, ratio: ratios[min(max(areaRatio, 0), 3)]) { [weak self] rect in
            guard let self, let rect else { return }
            self.displayID = id
            self.area = rect
            self.mode = .area
            self.sourceChanged()
        }
    }

    func toggleCamera() {
        Task {
            if await camera.setEnabled(!camera.enabled) {
                // Da tiempo a que macOS registre la ventana de la cámara
                try? await Task.sleep(for: .milliseconds(200))
                sourceChanged()
            } else {
                errorMessage = "Activa el permiso de cámara en Ajustes del Sistema."
            }
        }
    }

    /// Aplica la fuente actual: recoloca la cámara y, si se está grabando, cambia en vivo.
    func sourceChanged() {
        let previous = updateTask
        updateTask = Task {
            await previous?.value
            guard CGPreflightScreenCaptureAccess(), let new = try? await makeTarget() else { return }
            camera.place(in: new.region)
            guard let session, phase.isActive || phase == .saving else { return }
            apply(new, to: session.config)
            self.session = (new.filter, session.config)
            target = new
            overlays.showFrame(new.region)
            do { try await current?.update(filter: new.filter, config: session.config) }
            catch { errorMessage = "No se pudo cambiar la fuente: \(error.localizedDescription)" }
        }
    }

    func updatePreview() async {
        guard phase != .saving, hasPermission, NSApp.occlusionState.contains(.visible) else { return }
        guard let target = try? await makeTarget() else { preview = nil; return }
        let config = SCStreamConfiguration()
        config.sourceRect = target.sourceRect
        config.width = 1280
        config.height = max(2, Int(1280 * target.region.height / max(1, target.region.width)))
        config.showsCursor = showCursor
        if let image = try? await SCScreenshotManager.captureImage(contentFilter: target.filter,
                                                                   configuration: config) {
            preview = NSImage(cgImage: image, size: .zero)
        }
    }

    // La cámara se compone como una ventana más: lo que ves es lo que se graba
    private func makeTarget() async throws -> Target {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let cameraWindow = content.windows.first { $0.windowID == camera.windowID }

        if mode == .window {
            guard let window = content.windows.first(where: { $0.windowID == windowID }), window.isOnScreen else {
                throw RecorderError("La ventana no está visible. Ve a su Espacio o quítale el minimizado.")
            }
            let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
            guard let display = content.displays.first(where: { $0.frame.contains(center) }) ?? content.displays.first
            else { throw RecorderError("No hay pantallas disponibles.") }
            let pid = window.owningApplication?.processID
            var included = content.windows.filter { $0.isOnScreen && $0.owningApplication?.processID == pid }
            if let cameraWindow { included.append(cameraWindow) }
            let region = window.frame.intersection(display.frame)
            return Target(filter: SCContentFilter(display: display, including: included),
                          sourceRect: region.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY),
                          region: region, windows: Set(included.map(\.windowID)))
        }

        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw RecorderError("La pantalla elegida ya no está disponible.")
        }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        // Se excluyen los controles flotantes, pero no la cámara ni la ventana de JechRec
        let visible = hideWhileRecording ? [] : Set(mainWindows.map { CGWindowID($0.windowNumber) })
        var excepted = content.windows.filter { visible.contains($0.windowID) && $0.isOnScreen }
        if let cameraWindow { excepted.append(cameraWindow) }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: excepted)
        var source = CGRect(origin: .zero, size: display.frame.size)
        if mode == .area {
            guard let area else { throw RecorderError("Primero selecciona un área.") }
            source = area
        }
        return Target(filter: filter, sourceRect: source,
                      region: source.offsetBy(dx: display.frame.minX, dy: display.frame.minY),
                      windows: Set(excepted.map(\.windowID)))
    }

    private func apply(_ target: Target, to config: SCStreamConfiguration) {
        config.sourceRect = target.sourceRect
    }

    private func makeConfiguration(for target: Target) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let scale = CGFloat(target.filter.pointPixelScale)
        var width = target.region.width * scale, height = target.region.height * scale
        // El tamaño de salida queda fijo durante toda la grabación
        if canvas != .native {
            let short = CGFloat(canvas.rawValue)
            let factor = short / min(width, height)
            width *= factor
            height *= factor
        }
        config.width = Int(width) / 2 * 2
        config.height = Int(height) / 2 * 2
        config.scalesToFit = true
        config.preservesAspectRatio = true
        config.captureResolution = .best
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        config.queueDepth = 6
        config.showsCursor = showCursor
        config.showMouseClicks = showClicks
        config.capturesAudio = systemAudio
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = microphone
        if microphone, microphones.contains(where: { $0.uniqueID == micID }) {
            config.microphoneCaptureDeviceID = micID
        }
        apply(target, to: config)
        return config
    }

    // Sigue la ventana grabada si se mueve, cambia de tamaño o abre menús
    private func follow() {
        guard phase.isActive else { return }
        Task {
            guard let new = try? await makeTarget() else { return }
            if new.sourceRect != target?.sourceRect || new.windows != target?.windows { sourceChanged() }
        }
    }

    // MARK: Grabación

    func toggleRecording() {
        switch phase {
        case .idle: start()
        case .countdown: cancelCountdown()
        case .recording, .paused: Task { await stop() }
        case .saving: break
        }
    }

    private func start() {
        guard phase == .idle else { return }
        guard CGPreflightScreenCaptureAccess() else { return requestPermission() }
        if (mode == .window && windowID == nil) || (mode == .area && area == nil) {
            errorMessage = mode == .window ? "Primero elige una ventana." : "Primero selecciona un área."
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        errorMessage = nil
        phase = .countdown

        countdownTask = Task {
            if microphone, await AVCaptureDevice.requestAccess(for: .audio) == false {
                return fail("Activa el permiso de micrófono en Ajustes del Sistema.")
            }
            if hideWhileRecording { mainWindows.forEach { $0.miniaturize(nil) } }
            for n in stride(from: countdownSeconds, to: 0, by: -1) {
                overlays.showCountdown(n)
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            overlays.hideCountdown()
            do {
                if mode == .window { await revealWindow() }
                if Task.isCancelled { return }
                await updateTask?.value
                let first = try await makeTarget()
                camera.place(in: first.region)
                if Task.isCancelled { return }
                target = first
                session = (first.filter, makeConfiguration(for: first))
                let folder = library.folder.appendingPathComponent(".partes-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                workFolder = folder
                segments = []
                accumulated = 0
                elapsed = 0
                try await startSegment()
                if Task.isCancelled {
                    await endSegment()
                    segments = []
                    try? FileManager.default.removeItem(at: folder)
                    return
                }
                phase = .recording
                overlays.showFrame(first.region)
                overlays.showControls(model: self)
                follower = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.follow() }
                }
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        overlays.hideCountdown()
        phase = .idle
    }

    func togglePause() {
        guard !busy, phase.isActive else { return }
        busy = true
        Task {
            defer { busy = false }
            if phase == .recording {
                phase = .paused
                await endSegment()
            } else {
                do {
                    try await startSegment()
                    phase = .recording
                } catch {
                    errorMessage = error.localizedDescription
                    await save()
                }
            }
        }
    }

    func stop() async {
        guard !busy, phase.isActive else { return }
        busy = true
        defer { busy = false }
        await save()
    }

    func finishForQuit() async {
        if phase == .countdown { cancelCountdown() }
        while busy || phase == .saving { try? await Task.sleep(for: .milliseconds(200)) }
        await stop()
    }

    private func save() async {
        let wasRecording = phase == .recording
        phase = .saving
        follower?.invalidate()
        if wasRecording || current != nil { await endSegment() }
        overlays.hideControls()
        overlays.hideFrame()

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'a las' HH.mm.ss"
        let prefix = filePrefix.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        let output = library.folder.appendingPathComponent(
            "\(prefix.isEmpty ? "Grabacion" : prefix) \(formatter.string(from: Date())).\(container.rawValue)")
        do {
            try await Merger.merge(segments, into: output, fileType: container.fileType)
            if let workFolder { try? FileManager.default.removeItem(at: workFolder) }
        } catch {
            errorMessage = "No se pudo unir la grabación: \(error.localizedDescription). Las partes siguen en \(workFolder?.path ?? "")"
        }
        session = nil
        target = nil
        segments = []
        phase = .idle
        library.reload()
        mainWindows.forEach { $0.deminiaturize(nil) }
    }

    private func fail(_ message: String) {
        overlays.hideCountdown()
        overlays.hideControls()
        overlays.hideFrame()
        if let workFolder, segments.isEmpty { try? FileManager.default.removeItem(at: workFolder) }
        session = nil
        phase = .idle
        errorMessage = message
        mainWindows.forEach { $0.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
    }

    private func startSegment() async throws {
        guard let session, let workFolder else { throw RecorderError("No hay una sesión activa.") }
        let url = workFolder.appendingPathComponent("parte-\(segments.count).\(container.rawValue)")
        let recorder = SegmentRecorder(url: url, fileType: container.fileType, codec: useHEVC ? .hevc : .h264)
        recorder.onUnexpectedStop = { [weak self] error in
            guard let self, self.phase == .recording else { return }
            self.errorMessage = "La captura se detuvo: \(error.localizedDescription)"
            Task { await self.stop() }
        }
        try await recorder.start(filter: session.filter, config: session.config)
        current = recorder
        segmentStart = Date()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let start = self.segmentStart else { return }
                self.elapsed = self.accumulated + Date().timeIntervalSince(start)
            }
        }
    }

    private func endSegment() async {
        ticker?.invalidate()
        if let segmentStart { accumulated += Date().timeIntervalSince(segmentStart) }
        segmentStart = nil
        guard let recorder = current else { return }
        current = nil
        if await recorder.stop() { segments.append(recorder.url) }
        else { errorMessage = "Una parte de la grabación no se pudo cerrar correctamente." }
    }
}

struct RecorderError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum Prefs {
    static let store = UserDefaults.standard
    static func bool(_ key: String, _ fallback: Bool) -> Bool { store.object(forKey: key) as? Bool ?? fallback }
    static func int(_ key: String, _ fallback: Int) -> Int { store.object(forKey: key) as? Int ?? fallback }
    static func string(_ key: String, _ fallback: String) -> String { store.string(forKey: key) ?? fallback }
    static func set(_ value: Any, _ key: String) { store.set(value, forKey: key) }
}
