import SwiftUI
import AppKit

@main
struct JechRecApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = RecorderModel.shared

    var body: some Scene {
        Window("JechRec", id: "main") {
            MainView()
                .environmentObject(model)
                .environmentObject(model.camera)
                .frame(minWidth: 620, minHeight: 500)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1100, height: 760)

        Settings {
            SettingsView().environmentObject(model)
        }

        MenuBarExtra {
            MenuContent().environmentObject(model)
        } label: {
            Image(systemName: model.phase.isActive ? "record.circle.fill" : "record.circle")
            if model.phase.isActive { Text(model.clock) }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        MainActor.assumeIsolated {
            HotKeys.shared.handler = { RecorderModel.shared.perform($0) }
            HotKeys.shared.registerAll()
        }
    }

    // Si hay una grabación en curso, se guarda antes de salir
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let model = MainActor.assumeIsolated { RecorderModel.shared }
        guard MainActor.assumeIsolated({ model.phase != .idle }) else { return .terminateNow }
        Task { @MainActor in
            await model.finishForQuit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

struct MenuContent: View {
    @EnvironmentObject var model: RecorderModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach(Action.allCases) { action in
            Button(HotKeys.shared.shortcuts[action]?.enabled == true
                   ? "\(action.title)  \(HotKeys.shared.label(for: action))" : action.title) {
                model.perform(action)
            }
        }
        Divider()
        Button("Abrir JechRec") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        SettingsLink { Text("Ajustes...") }
        Button("Salir") { NSApp.terminate(nil) }
    }
}
