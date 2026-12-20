import Darwin
import SwiftUI

@main
struct CacheHuggerApp: App {
    @State private var model = AppModel()

    init() {
        // Looking at a model must not make it appear recently used.
        setiopolicy_np(IOPOL_TYPE_VFS_ATIME_UPDATES, IOPOL_SCOPE_PROCESS, IOPOL_ATIME_UPDATES_OFF)
    }

    var body: some Scene {
        Window("CacheHugger", id: "main") {
            MainView()
                .environment(model)
                .frame(minWidth: 860, minHeight: 520)
        }
        .defaultSize(width: 1240, height: 780)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About CacheHugger", systemImage: "info.circle", action: showAboutPanel)
            }
            SidebarCommands()
            InspectorCommands()
            CommandGroup(after: .sidebar) {
                Button("Refresh", systemImage: "arrow.clockwise") { model.refresh() }
                    .keyboardShortcut("r")
                Divider()
            }
            CommandGroup(replacing: .help) {
                Link("Hugging Face Cache Documentation",
                     destination: URL(string: "https://huggingface.co/docs/hub/local-cache")!)
            }
        }

        Settings {
            SettingsView().environment(model)
        }
    }

    /// The standard panel, with the Git commit in place of the build number when the build recorded one.
    private func showAboutPanel() {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [:]
        if let commit = Bundle.main.object(forInfoDictionaryKey: "GitCommit") as? String, !commit.isEmpty {
            options[.version] = commit
        }
        NSApplication.shared.orderFrontStandardAboutPanel(options: options)
        NSApplication.shared.activate()
    }
}
