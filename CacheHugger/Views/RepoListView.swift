import CacheKit
import SwiftUI

struct RepoListView: View {
    @Environment(AppModel.self) private var model
    let section: Section
    @State private var search = ""
    @State private var order = [KeyPathComparator(\Repo.size, order: .reverse)]

    private var rows: [Repo] {
        let repos = model.repos(in: section)
        let matching = search.isEmpty ? repos : repos.filter { repo in
            [repo.id.name, repo.metadata.architecture, repo.metadata.task, repo.typeTitle, repo.metadata.type?.title,
             repo.formatTitle, repo.quantizationTitle]
                .contains { $0?.localizedStandardContains(search) == true }
        }
        return matching.sorted(using: order)
    }

    var body: some View {
        @Bindable var model = model
        let rows = rows
        Table(rows, selection: $model.selection, sortOrder: $order) {
            TableColumn("Name", value: \.id.name, comparator: .localizedStandard) { NameCell(repo: $0) }
                .width(min: 180, ideal: 280)
            TableColumn("Size", value: \.size) { repo in
                Text(repo.size.bytes).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 64, ideal: 76, max: 100)
            TableColumn("Type", value: \.typeTitle) { repo in
                Text(repo.typeTitle).foregroundStyle(.secondary).help(repo.metadata.type?.explanation ?? "")
            }
            .width(min: 112, ideal: 116)
            TableColumn("Format", value: \.formatTitle) { Text($0.formatTitle).foregroundStyle(.secondary) }
                .width(min: 88, ideal: 92)
            TableColumn("Quantization", value: \.quantizationTitle) { repo in
                Text(repo.quantizationSummary).foregroundStyle(.secondary).help(repo.quantizationTitle)
            }
            .width(min: 100, ideal: 120)
            TableColumn("Used By") { UsersCell(model: model, repo: $0) }
                .width(min: 60, ideal: 70)
            TableColumn("Last Access", value: \.lastAccessedForSorting) { repo in
                if let date = repo.lastAccessed {
                    Text(date, format: .relative(presentation: .named)).foregroundStyle(.secondary)
                }
            }
            .width(min: 80, ideal: 100)
        }
        .contextMenu(forSelectionType: RepoID.self) { RepoActions(ids: $0) } primaryAction: { _ in model.showsInspector = true }
        .onDeleteCommand { if !model.selection.isEmpty { model.requestDeletion(of: model.selection) } }
        .searchable(text: $search, placement: .toolbar, prompt: "Name, type, format")
        .overlay {
            if rows.isEmpty {
                if search.isEmpty { emptyState } else { ContentUnavailableView.search(text: search) }
            }
        }
        .navigationTitle(title)
        .navigationSubtitle(subtitle(rows))
        .toolbar {
            RefreshButton()
            ToolbarItem {
                Button("Delete", systemImage: "trash") { model.requestDeletion(of: model.selection) }
                    .disabled(model.selection.isEmpty)
                    .help("Delete the selected repositories from the cache")
            }
        }
        .inspector(isPresented: $model.showsInspector) {
            inspector
                .inspectorColumnWidth(min: 290, ideal: 340, max: 480)
                .toolbar {
                    Spacer()
                    Button("Inspector", systemImage: "sidebar.trailing") { model.showsInspector.toggle() }
                        .help("Show or hide details")
                }
        }
    }

    @ViewBuilder private var inspector: some View {
        let selected = model.selection.compactMap { model.snapshot?.repo($0) }
        if selected.count == 1, let repo = selected.first {
            RepoDetailView(repo: repo).id(repo.id)
        } else if selected.isEmpty {
            ContentUnavailableView("No Selection", systemImage: "cube")
        } else {
            let plan = model.snapshot?.plan(for: selected.map { .repo($0.id) })
            ContentUnavailableView("\(selected.count) Repositories", systemImage: "square.stack",
                description: Text("Deleting them frees \((plan?.freedBytes ?? 0).bytes)."))
        }
    }

    @ViewBuilder private var emptyState: some View {
        if section == .inUse {
            ContentUnavailableView("Nothing Is Open", systemImage: "bolt.slash",
                description: Text("Repositories appear here while a running app reads or downloads their files."))
        } else if section == .other {
            ContentUnavailableView("All Accounted For", systemImage: "checkmark.circle",
                description: Text("Every repository is used by an app that CacheHugger knows."))
        } else {
            ContentUnavailableView("Nothing Cached", systemImage: "cube.transparent")
        }
    }

    private var title: String {
        switch section {
        case .kind(let kind): kind.pluralTitle
        case .type(let type): type.shortTitle
        case .mixtureOfExperts: "Mixture of Experts"
        case .inUse: "Open Now"
        case .library: LibraryApp.title
        case .splash: SplashApp.name
        case .other: "Other"
        default: "All"
        }
    }

    private func subtitle(_ rows: [Repo]) -> String {
        "\(rows.count) \(rows.count == 1 ? "repository" : "repositories"), \(rows.reduce(0) { $0 + $1.size }.bytes)"
    }
}

private struct NameCell: View {
    let repo: Repo

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: repo.id.kind.symbol)
                .foregroundStyle(repo.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(repo.formatGroup.color))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(repo.id.shortName).lineLimit(1)
                Text(repo.id.owner ?? "Hugging Face").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if repo.isDownloading {
                Image(systemName: "arrow.down.circle").foregroundStyle(.tint).help("Downloading")
                    .accessibilityLabel("Downloading")
            } else if !repo.brokenFiles.isEmpty {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).help("Some files are missing")
                    .accessibilityLabel("Some files are missing")
            }
        }
        .padding(.vertical, 3)
        .help(repo.id.name)
    }
}

private struct UsersCell: View {
    /// Passed in because a table can update cells outside its environment while rows change,
    /// and a missing environment object is a crash.
    let model: AppModel
    let repo: Repo

    var body: some View {
        let users = model.users(of: repo)
        HStack(spacing: 4) {
            ForEach(users) { user in
                AppIcon(url: user.application)
                    .overlay(alignment: .bottomTrailing) { Circle().fill(.green).stroke(.background).frame(width: 6, height: 6) }
                    .help("Open in \(user.displayName)")
                    .accessibilityLabel("Open in \(user.displayName)")
            }
            if model.library[repo.id] != nil {
                ForEach(LibraryApp.installed, id: \.app) { entry in
                    if !users.contains(where: { $0.application?.path == entry.url.path }) {
                        AppIcon(url: entry.url)
                            .help("Listed in \(entry.app.name)")
                            .accessibilityLabel("Listed in \(entry.app.name)")
                    }
                }
            }
            if let url = SplashApp.url, !model.splashModels(using: repo.id).isEmpty,
               !users.contains(where: { $0.application?.path == url.path }) {
                AppIcon(url: url)
                    .help("Installed in \(SplashApp.name)")
                    .accessibilityLabel("Installed in \(SplashApp.name)")
            }
        }
    }
}

/// Menu items for one or more repositories.
struct RepoActions: View {
    @Environment(AppModel.self) private var model
    let ids: Set<RepoID>

    var body: some View {
        if !ids.isEmpty {
            Button("Show in Finder", systemImage: "folder") {
                revealInFinder(ids.compactMap { model.snapshot?.repo($0)?.url })
            }
            if ids.count == 1, let id = ids.first {
                Link(destination: id.webURL) { Label("Open on Hugging Face", systemImage: "safari") }
                Button("Copy Name", systemImage: "document.on.document") { copyToPasteboard(id.name) }
            }
            Divider()
            Button("Delete…", systemImage: "trash", role: .destructive) { model.requestDeletion(of: ids) }
        }
    }
}
