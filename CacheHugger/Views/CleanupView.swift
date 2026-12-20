import CacheKit
import SwiftUI

struct CleanupView: View {
    @Environment(AppModel.self) private var model
    /// What the user switched away from the default, so that new findings start with sensible values.
    @State private var toggled: Set<DeletionItem> = []

    private var selected: Set<DeletionItem> {
        Set(model.suggestions.flatMap { group in group.candidates.map(\.item).filter { isOn($0, group.reason) } })
    }

    var body: some View {
        let selected = selected
        let freed = model.snapshot?.plan(for: selected).freedBytes ?? 0
        Group {
            if model.suggestions.isEmpty {
                ContentUnavailableView("All Clean", systemImage: "sparkles",
                    description: Text("There are no leftovers in the cache."))
            } else {
                Form {
                    ForEach(model.suggestions) { group in
                        SwiftUI.Section {
                            ForEach(group.candidates) { candidate in
                                Toggle(isOn: binding(candidate.item, group.reason)) {
                                    HStack {
                                        Text(title(candidate, group.reason))
                                        Spacer()
                                        Text(candidate.size.bytes).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                                .toggleStyle(.checkbox)
                            }
                        } header: {
                            Text(group.reason.title)
                        } footer: {
                            Text(group.reason.explanation)
                        }
                    }
                }
                .formStyle(.grouped)
            }
        }
        .navigationTitle("Clean Up")
        .navigationSubtitle(model.suggestions.isEmpty ? "" : "\(freed.bytes) selected")
        .toolbar {
            RefreshButton()
            ToolbarItem(placement: .primaryAction) {
                Button("Delete Selected…") {
                    model.pendingDeletion = PendingDeletion(title: "Delete the selected leftovers?", items: selected)
                }
                .buttonStyle(.glassProminent)
                .disabled(selected.isEmpty)
            }
        }
    }

    private func isOn(_ item: DeletionItem, _ reason: CleanupSuggestion.Reason) -> Bool {
        reason.isSafe != toggled.contains(item)
    }

    private func binding(_ item: DeletionItem, _ reason: CleanupSuggestion.Reason) -> Binding<Bool> {
        Binding { isOn(item, reason) } set: { _ in toggled.formSymmetricDifference([item]) }
    }

    private func title(_ candidate: CleanupSuggestion.Candidate, _ reason: CleanupSuggestion.Reason) -> String {
        switch candidate.item {
        case .revision(let repo, let commit): "\(repo.name) (\(commit.prefix(8)))"
        case .transferCache: "Xet transfer cache and logs"
        case .unusedSharedBlobs: "Files shared between repositories"
        default: candidate.repo?.name ?? reason.title
        }
    }
}

private extension CleanupSuggestion.Reason {
    var title: String {
        switch self {
        case .abandonedDownloads: "Abandoned Downloads"
        case .unreferencedFiles: "Files Without a Model"
        case .leftoverFolders: "Empty Repositories"
        case .transferCache: "Transfer Cache"
        case .olderRevisions: "Older Revisions"
        }
    }

    var explanation: String {
        switch self {
        case .abandonedDownloads: "Parts of downloads that were interrupted. No process is working on them."
        case .unreferencedFiles: "Content that no revision points to any more."
        case .leftoverFolders: "Only a file list is left. The model itself is not cached."
        case .transferCache: "Speeds up uploads. Hugging Face tools create it again when needed."
        case .olderRevisions: "A newer revision is cached. Scripts that ask for exactly this one would download it again."
        }
    }
}
