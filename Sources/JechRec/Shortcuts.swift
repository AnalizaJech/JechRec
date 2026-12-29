import SwiftUI
import AppKit
import Carbon.HIToolbox

enum Action: String, CaseIterable, Identifiable {
    case record, pause, screen, window, area, camera
    var id: String { rawValue }

    var title: String {
        switch self {
        case .record: "Grabar o detener"
        case .pause: "Pausar o reanudar"
        case .screen: "Fuente: pantalla completa"
        case .window: "Fuente: elegir ventana"
        case .area: "Fuente: elegir área"
        case .camera: "Mostrar u ocultar cámara"
        }
    }

    var defaultShortcut: Shortcut {
        let main = UInt32(cmdKey | optionKey), alt = UInt32(controlKey | optionKey)
        return switch self {
        case .record: Shortcut(key: UInt32(kVK_ANSI_R), modifiers: main, text: "R")
        case .pause: Shortcut(key: UInt32(kVK_ANSI_P), modifiers: main, text: "P")
        case .screen: Shortcut(key: UInt32(kVK_ANSI_1), modifiers: alt, text: "1")
        case .window: Shortcut(key: UInt32(kVK_ANSI_2), modifiers: alt, text: "2")
        case .area: Shortcut(key: UInt32(kVK_ANSI_3), modifiers: alt, text: "3")
        case .camera: Shortcut(key: UInt32(kVK_ANSI_C), modifiers: alt, text: "C")
        }
    }
}

struct Shortcut: Codable, Equatable {
    var key: UInt32
    var modifiers: UInt32
    var text: String

    static let disabled = Shortcut(key: .max, modifiers: 0, text: "")
    var enabled: Bool { key != .max }

    var label: String {
        guard enabled else { return "Sin atajo" }
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result + text
    }
}

@MainActor
final class HotKeys: ObservableObject {
    static let shared = HotKeys()
    var handler: ((Action) -> Void)?
    @Published private(set) var shortcuts: [Action: Shortcut] = [:]
    @Published private(set) var failed: Set<Action> = []
    @Published var lastFired = ""
    private var references: [EventHotKeyRef] = []
    private var installed = false

    private init() {
        for action in Action.allCases {
            let saved = Prefs.store.data(forKey: "shortcut.\(action.rawValue)")
                .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
            shortcuts[action] = saved ?? action.defaultShortcut
        }
    }

    func label(for action: Action) -> String { shortcuts[action]?.label ?? "" }

    func set(_ shortcut: Shortcut, for action: Action) {
        shortcuts[action] = shortcut
        Prefs.store.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut.\(action.rawValue)")
    }

    func restoreDefaults() {
        unregisterAll()
        for action in Action.allCases { set(action.defaultShortcut, for: action) }
        registerAll()
    }

    func unregisterAll() {
        references.forEach { UnregisterEventHotKey($0) }
        references = []
    }

    func registerAll() {
        unregisterAll()
        failed = []
        install()
        for (index, action) in Action.allCases.enumerated() {
            guard let shortcut = shortcuts[action], shortcut.enabled else { continue }
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(shortcut.key, shortcut.modifiers,
                                             EventHotKeyID(signature: OSType(0x4A45_4348), id: UInt32(index)),
                                             GetEventDispatcherTarget(), 0, &reference)
            if status == noErr, let reference { references.append(reference) } else { failed.insert(action) }
        }
    }

    private func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let index = Int(id.id)
            MainActor.assumeIsolated {
                if Action.allCases.indices.contains(index) {
                    let action = Action.allCases[index]
                    HotKeys.shared.lastFired = "\(action.title) a las \(Date().formatted(date: .omitted, time: .standard))"
                    HotKeys.shared.handler?(action)
                }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

/// Botón que escucha la siguiente combinación de teclas.
struct ShortcutField: View {
    let action: Action
    @ObservedObject private var hotKeys = HotKeys.shared
    @State private var monitor: Any?

    var body: some View {
        LabeledContent(action.title) {
            HStack {
                if hotKeys.failed.contains(action) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .help("Otra app ya usa esta combinación")
                }
                Button(monitor == nil ? hotKeys.label(for: action) : "Presiona las teclas...") { listen() }
                    .frame(minWidth: 150, alignment: .trailing)
                Button {
                    finish()
                    hotKeys.set(.disabled, for: action)
                    hotKeys.registerAll()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .disabled(hotKeys.shortcuts[action]?.enabled != true)
                .help("Quitar atajo")
            }
        }
        .onDisappear { finish() }
    }

    private func listen() {
        guard monitor == nil else { return finish() }
        hotKeys.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { finish(); return nil }
            var modifiers: UInt32 = 0
            if event.modifierFlags.contains(.command) { modifiers |= UInt32(cmdKey) }
            if event.modifierFlags.contains(.option) { modifiers |= UInt32(optionKey) }
            if event.modifierFlags.contains(.control) { modifiers |= UInt32(controlKey) }
            // Exige ⌘, ⌥ o ⌃ para no secuestrar teclas normales
            guard modifiers != 0 else { return nil }
            if event.modifierFlags.contains(.shift) { modifiers |= UInt32(shiftKey) }
            let text = event.keyCode == 49 ? "Espacio" : (event.charactersIgnoringModifiers ?? "?").uppercased()
            let new = Shortcut(key: UInt32(event.keyCode), modifiers: modifiers, text: text)
            let taken = Action.allCases.contains {
                $0 != action && hotKeys.shortcuts[$0]?.key == new.key && hotKeys.shortcuts[$0]?.modifiers == new.modifiers
            }
            if taken { NSSound.beep() } else { hotKeys.set(new, for: action); finish() }
            return nil
        }
    }

    private func finish() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        hotKeys.registerAll()
    }
}
