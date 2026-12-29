import SwiftUI
import ScreenCaptureKit
import AVFoundation

enum Pane: String, CaseIterable, Identifiable {
    case record = "Grabar", camera = "Cámara", shortcuts = "Atajos", library = "Biblioteca"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .record: "record.circle"
        case .camera: "web.camera"
        case .shortcuts: "keyboard"
        case .library: "film.stack"
        }
    }
}

struct MainView: View {
    @EnvironmentObject var model: RecorderModel
    @State private var pane: Pane? = .record

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { item in
                Label(item.rawValue, systemImage: item.symbol).tag(item)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190, max: 240)
            .safeAreaInset(edge: .bottom) {
                Text("JechRec 4.1").font(.caption).foregroundStyle(.tertiary).padding(8)
            }
        } detail: {
            VStack(spacing: 0) {
                notices
                switch pane ?? .record {
                case .record: RecordPane()
                case .camera: CameraPane()
                case .shortcuts: ShortcutsPane()
                case .library: LibraryPane(library: model.library)
                }
            }
            .navigationTitle((pane ?? .record).rawValue)
            .navigationSubtitle(model.phase.isActive ? model.clock : "")
        }
        .sheet(isPresented: $model.showWindowPicker) { WindowPicker() }
        .task { await model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refresh() }
        }
    }

    @ViewBuilder private var notices: some View {
        if !model.hasPermission {
            banner("Falta el permiso de Grabación de pantalla. Actívalo y reabre JechRec.",
                   "lock.shield", .orange, "Permitir") { model.requestPermission() }
        }
        if let message = model.errorMessage {
            banner(message, "exclamationmark.triangle.fill", .yellow, "Cerrar") { model.errorMessage = nil }
        }
    }

    private func banner(_ text: String, _ symbol: String, _ color: Color, _ label: String,
                        action: @escaping () -> Void) -> some View {
        HStack {
            Label(text, systemImage: symbol).textSelection(.enabled)
            Spacer()
            Button(label, action: action)
        }
        .padding(12)
        .background(color.opacity(0.15), in: .rect(cornerRadius: 12))
        .padding([.horizontal, .top], 12)
    }
}

struct RecordPane: View {
    @EnvironmentObject var model: RecorderModel

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                if proxy.size.width >= 820 {
                    HStack(alignment: .top, spacing: 20) {
                        stage
                        SettingsColumn().frame(width: 320)
                    }
                    .padding(20)
                } else {
                    VStack(spacing: 20) {
                        stage
                        SettingsColumn()
                    }
                    .padding(16)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            // Al grabar solo queda la barra flotante, que no sale en el video
            if !model.phase.isActive && model.phase != .saving { RecordDock().padding(.bottom, 12) }
        }
    }

    private var stage: some View {
        VStack(spacing: 14) {
            PreviewStage()
            Picker("Fuente", selection: Binding(get: { model.mode }, set: { choose($0) })) {
                ForEach(SourceMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            sourceOptions
        }
        .disabled(model.phase != .idle)
    }

    @ViewBuilder private var sourceOptions: some View {
        switch model.mode {
        case .display:
            if model.displays.count > 1 {
                Picker("Pantalla", selection: $model.displayID) {
                    ForEach(model.displays, id: \.displayID) { display in
                        Text(NSScreen.screens.first { $0.displayID == display.displayID }?.localizedName ?? "Pantalla")
                            .tag(display.displayID)
                    }
                }
                .onChange(of: model.displayID) { model.sourceChanged() }
            }
        case .window:
            HStack {
                Text(model.windowID == nil ? "Ninguna ventana elegida" : model.windowName).lineLimit(1)
                Spacer()
                Button("Elegir ventana...") { model.perform(.window) }
            }
        case .area:
            HStack {
                Picker("Proporción", selection: $model.areaRatio) {
                    Text("Libre").tag(0)
                    Text("16:9").tag(1)
                    Text("9:16").tag(2)
                    Text("1:1").tag(3)
                }
                .fixedSize()
                Spacer()
                Button("Seleccionar área...") { model.pickArea() }
            }
        }
    }

    private func choose(_ mode: SourceMode) {
        switch mode {
        case .display: model.selectScreen()
        case .window:
            if model.windowID == nil { model.perform(.window) }
            else { model.mode = .window; model.sourceChanged() }
        case .area:
            if model.area == nil { model.pickArea() }
            else { model.mode = .area; model.sourceChanged() }
        }
    }
}

/// Muestra lo que saldrá en el video, con la cámara incluida.
struct PreviewStage: View {
    @EnvironmentObject var model: RecorderModel

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.black.opacity(0.85))
            if let image = model.preview {
                Image(nsImage: image).resizable().scaledToFit().padding(8)
            } else {
                Label("Vista previa no disponible", systemImage: "eye.slash").foregroundStyle(.secondary)
            }
        }
        .aspectRatio(16.0 / 10, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .task {
            while !Task.isCancelled {
                await model.updatePreview()
                try? await Task.sleep(for: .milliseconds(800))
            }
        }
    }
}

struct RecordDock: View {
    @EnvironmentObject var model: RecorderModel
    @EnvironmentObject var camera: CameraController

    var body: some View {
        HStack(spacing: 18) {
            option("Cámara", camera.enabled ? "video.fill" : "video.slash", camera.enabled) { model.toggleCamera() }
            option("Micrófono", model.microphone ? "mic.fill" : "mic.slash", model.microphone) {
                model.microphone.toggle()
            }
            option("Sistema", model.systemAudio ? "speaker.wave.2.fill" : "speaker.slash", model.systemAudio) {
                model.systemAudio.toggle()
            }
            Divider().frame(height: 36)
            Button { model.toggleRecording() } label: {
                Label(model.phase == .countdown ? "Cancelar" : "Grabar", systemImage: "record.circle")
                    .font(.title3.weight(.semibold))
                    .frame(minWidth: 130)
            }
            .buttonStyle(.glassProminent)
            .tint(.red)
            .controlSize(.extraLarge)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
    }

    private func option(_ name: String, _ symbol: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.title3).frame(height: 22)
                Text(name).font(.caption)
            }
            .frame(minWidth: 62)
            .foregroundStyle(on ? Color.accentColor : Color.secondary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(on ? "Activado" : "Desactivado")
    }
}

struct SettingsColumn: View {
    @EnvironmentObject var model: RecorderModel

    var body: some View {
        VStack(spacing: 16) {
            OutputCard(library: model.library)
            card("Video", "video") {
                picker("Resolución", $model.canvas) { ForEach(OutputSize.allCases) { Text($0.title).tag($0) } }
                picker("FPS", $model.fps) { Text("30").tag(30); Text("60").tag(60) }
                picker("Códec", $model.useHEVC) { Text("HEVC").tag(true); Text("H.264").tag(false) }
                picker("Cuenta regresiva", $model.countdownSeconds) {
                    Text("No").tag(0); Text("3 s").tag(3); Text("5 s").tag(5); Text("10 s").tag(10)
                }
                Toggle("Mostrar cursor", isOn: $model.showCursor)
                Toggle("Resaltar clics", isOn: $model.showClicks)
                Toggle("Ocultar JechRec al grabar", isOn: $model.hideWhileRecording)
                    .onChange(of: model.hideWhileRecording) { model.sourceChanged() }
            }
            if model.microphone {
                card("Micrófono", "mic") {
                    picker("Entrada", $model.micID) {
                        Text("Predeterminada").tag("")
                        ForEach(model.microphones, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                    }
                }
            }
        }
        .disabled(model.phase != .idle)
    }

    private func picker<V: Hashable, C: View>(_ title: String, _ value: Binding<V>,
                                              @ViewBuilder content: () -> C) -> some View {
        Picker(title, selection: value, content: content)
    }
}

struct OutputCard: View {
    @EnvironmentObject var model: RecorderModel
    @ObservedObject var library: Library

    var body: some View {
        card("Guardar en", "folder") {
            Text((library.folder.path as NSString).abbreviatingWithTildeInPath)
                .font(.callout)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
            HStack {
                Button("Cambiar carpeta...") { library.chooseFolder() }
                Button("Abrir") { library.openFolder() }
            }
            TextField("Nombre de archivo", text: $model.filePrefix)
            Picker("Formato", selection: $model.container) {
                ForEach(Container.allCases) { Text($0.rawValue.uppercased()).tag($0) }
            }
        }
    }
}

@MainActor
func card<C: View>(_ title: String, _ symbol: String, @ViewBuilder content: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 10) {
        Label(title, systemImage: symbol).font(.headline)
        content()
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 18))
}

struct CameraPane: View {
    @EnvironmentObject var model: RecorderModel
    @EnvironmentObject var camera: CameraController

    var body: some View {
        Form {
            Section {
                Toggle("Usar cámara", isOn: Binding(get: { camera.enabled }, set: { _ in model.toggleCamera() }))
                Picker("Cámara", selection: $camera.deviceID) {
                    Text("Predeterminada").tag("")
                    ForEach(camera.devices, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                }
                LabeledContent("Retrato, Luz de estudio y fondos") {
                    Button("Efectos de video...") { AVCaptureDevice.showSystemUserInterface(.videoEffects) }
                        .disabled(!camera.enabled)
                }
            } footer: {
                Text("En la cámara: arrastra para mover, tira de una esquina o usa la rueda o el pellizco para el tamaño, y doble clic para verte en grande.")
            }
            Section("Apariencia") {
                Picker("Forma", selection: $camera.shape) {
                    ForEach(CameraShape.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Sombra", isOn: $camera.shadow)
                Toggle("Efecto espejo", isOn: $camera.mirrored)
                Toggle("Solo cámara", isOn: $camera.full)
                Button("Restablecer posición y tamaño") { camera.resetPlacement() }
            }
        }
        .formStyle(.grouped)
    }
}

struct ShortcutsPane: View {
    @ObservedObject private var hotKeys = HotKeys.shared

    var body: some View {
        Form {
            Section {
                ForEach(Action.allCases) { ShortcutField(action: $0) }
                LabeledContent("Probar: presiona un atajo") {
                    Text(hotKeys.lastFired.isEmpty ? "Aún no se detecta ninguno" : hotKeys.lastFired)
                        .foregroundStyle(hotKeys.lastFired.isEmpty ? Color.secondary : Color.green)
                }
                Button("Restaurar atajos originales") { HotKeys.shared.restoreDefaults() }
            } header: {
                Text("Atajos globales")
            } footer: {
                Text("Haz clic en un atajo y presiona la nueva combinación. El botón con la X lo quita.")
            }
        }
        .formStyle(.grouped)
    }
}

struct WindowPicker: View {
    @EnvironmentObject var model: RecorderModel
    @State private var search = ""

    private var filtered: [WindowChoice] {
        search.isEmpty ? model.choices : model.choices.filter { $0.title.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                TextField("Buscar por app o título", text: $search).textFieldStyle(.roundedBorder)
                Button("Actualizar", systemImage: "arrow.clockwise") { Task { await model.openWindowPicker() } }
                    .disabled(model.loadingWindows)
                Button("Cancelar") { model.showWindowPicker = false }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14)], alignment: .leading, spacing: 14) {
                    ForEach(WindowPlace.allCases) { place in
                        let items = filtered.filter { $0.place == place }
                        if !items.isEmpty {
                            Section {
                                ForEach(items) { thumbnail($0) }
                            } header: {
                                Label(place.title, systemImage: place.symbol)
                                    .font(.headline)
                                    .padding(.top, 8)
                            }
                        }
                    }
                }
                if model.loadingWindows { ProgressView("Buscando ventanas...").padding() }
                else if filtered.isEmpty { ContentUnavailableView.search }
            }
        }
        .padding(16)
        .frame(width: 720, height: 500)
    }

    private func thumbnail(_ choice: WindowChoice) -> some View {
        Button { model.selectWindow(choice) } label: {
            VStack {
                Group {
                    if let image = choice.image { Image(nsImage: image).resizable().scaledToFit() }
                    else { Image(systemName: "macwindow").font(.largeTitle) }
                }
                .frame(height: 120)
                Text(choice.title).lineLimit(1).font(.callout)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

struct LibraryPane: View {
    @ObservedObject var library: Library

    var body: some View {
        Group {
            if library.items.isEmpty {
                ContentUnavailableView("Aún no hay videos", systemImage: "film.stack",
                                       description: Text("Tus grabaciones aparecerán aquí."))
            } else {
                List(library.items) { item in
                    RecordingRow(item: item)
                        .contentShape(.rect)
                        .onTapGesture(count: 2) { library.play(item) }
                        .contextMenu {
                            Button("Reproducir") { library.play(item) }
                            Button("Mostrar en Finder") { library.reveal(item) }
                            ShareLink(item: item.url)
                            Divider()
                            Button("Mover a la Papelera", role: .destructive) { library.trash(item) }
                        }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) {
            Button("Abrir carpeta", systemImage: "folder") { library.openFolder() }.padding(10)
        }
    }
}

struct RecordingRow: View {
    let item: Recording
    @State private var thumbnail: NSImage?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let thumbnail { Image(nsImage: thumbnail).resizable().scaledToFill() }
                else { Image(systemName: "film") }
            }
            .frame(width: 112, height: 70)
            .background(.quaternary)
            .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.url.deletingPathExtension().lastPathComponent)
                Text(ByteCountFormatter.string(fromByteCount: Int64(item.bytes), countStyle: .file))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: item.url) { thumbnail = await Library.thumbnail(for: item.url) }
    }
}

struct SettingsView: View {
    var body: some View {
        ShortcutsPane().frame(width: 540, height: 640)
    }
}
