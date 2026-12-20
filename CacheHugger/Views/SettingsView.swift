import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var choosesFolder = false

    var body: some View {
        Form {
            SwiftUI.Section {
                LabeledContent("Cache folder") {
                    Text(model.location.hub.path(percentEncoded: false))
                        .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }
                HStack {
                    Spacer()
                    if model.usesCustomLocation { Button("Use Standard Folder") { model.setLocation(nil) } }
                    Button("Choose…") { choosesFolder = true }
                }
            } footer: {
                Text("Choose the folder that HF_HOME or HF_HUB_CACHE points to if you moved the cache.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $choosesFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.setLocation(url) }
        }
        .fileDialogBrowserOptions(.includeHiddenFiles)
    }
}
