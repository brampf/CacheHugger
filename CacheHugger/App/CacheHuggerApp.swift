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
}
