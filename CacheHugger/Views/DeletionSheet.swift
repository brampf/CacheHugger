import CacheKit
import SwiftUI

/// Says exactly what a deletion does before it happens.
struct DeletionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let pending: PendingDeletion

    var body: some View {
        let plan = model.snapshot?.plan(for: pending.items) ?? DeletionPlan.empty
        let users = blockingUsers(plan)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(pending.title).font(.headline)
                Text("This frees \(plan.freedBytes.bytes) and can’t be undone. You can download the files again from Hugging Face as long as they are available there.")
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                if plan.keptSharedBytes > 0 {
                    note("\(plan.keptSharedBytes.bytes) stays on disk because other repositories use the same files.", "link")
                }
                let listed = plan.touchedRepos.filter { model.library[$0] != nil && model.snapshot?.repo($0)?.isEmpty == false }
                if !listed.isEmpty, removesUsableFiles {
                    note("\(LibraryApp.title) can no longer load \(listed.count == 1 ? "this model" : "\(listed.count) of these models").", "books.vertical")
                }
                let broken = model.splashModels(brokenBy: plan)
                if !broken.isEmpty {
                    note("\(SplashApp.name) needs these files for \(broken.formatted()) and would have to download them again.", "drop")
                }
                if !users.isEmpty {
                    note("Open in \(users.formatted()). Quit it or unload the model first.", "exclamationmark.triangle.fill")
                }
            }
            HStack {
                if model.isDeleting { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Delete", role: .destructive) { model.delete(pending) }
                    .disabled(!users.isEmpty || plan.isEmpty)
            }
            .disabled(model.isDeleting)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 440)
        .interactiveDismissDisabled(model.isDeleting)
    }

    private func note(_ text: String, _ symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).frame(width: 20).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var removesUsableFiles: Bool {
        pending.items.contains {
            switch $0 {
            case .repo, .revision, .files: true
            default: false
            }
        }
    }

    private func blockingUsers(_ plan: DeletionPlan) -> [String] {
        let whole = plan.removedRepos.compactMap { model.snapshot?.repo($0) }.flatMap(model.users(of:))
        let partial = model.processes.filter { !$0.identities.isDisjoint(with: plan.identities) }
        return Set((whole + partial).map(\.displayName)).sorted()
    }
}
