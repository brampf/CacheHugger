import CacheKit
import SwiftUI

/// Everything known about one repository.
struct RepoDetailView: View {
    @Environment(AppModel.self) private var model
    let repo: Repo
    @State private var showsAvailable = false

    var body: some View {
        Form {
            SwiftUI.Section { header }
            details
            usage
            contents
            if !repo.availableVariants.isEmpty { available }
            if !repo.revisions.isEmpty { revisions }
            related
        }
        .formStyle(.grouped)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(repo.id.shortName).font(.title3.weight(.semibold)).textSelection(.enabled)
                if let owner = repo.id.owner { Text(owner).foregroundStyle(.secondary) }
            }
            Text(repo.size.bytes).font(.system(.title, design: .rounded, weight: .semibold)).monospacedDigit()
            HStack {
                Button("Show in Finder", systemImage: "folder") { revealInFinder([repo.url]) }
                Link(destination: repo.id.webURL) { Label("Open on Hugging Face", systemImage: "safari") }
                    .help("Open on Hugging Face")
                Button("Delete…", systemImage: "trash", role: .destructive) { model.requestDeletion(of: [repo.id]) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var details: some View {
        let metadata = repo.metadata
        return SwiftUI.Section("Details") {
            if let type = metadata.type {
                LabeledContent("Type", value: type.title).help(type.explanation)
            } else if let value = metadata.task {
                LabeledContent("Task", value: value)
            }
            if metadata.isMixtureOfExperts, let experts = metadata.experts {
                LabeledContent("Experts", value: metadata.activeExperts.map { "\($0) of \(experts) active" } ?? "\(experts)")
                    .help("A mixture of experts uses only some of its weights for each token, so it runs faster than its size suggests.")
            }
            if repo.id.kind == .model { LabeledContent("Format", value: metadata.format.rawValue) }
            if let value = metadata.architecture { LabeledContent("Architecture", value: value) }
            if let value = metadata.sizeLabel { LabeledContent("Model size", value: value) }
            if let value = metadata.contextLength { LabeledContent("Context", value: "\(value.formatted()) tokens") }
            if let value = metadata.license { LabeledContent("License", value: value) }
            if let date = repo.lastAccessed {
                LabeledContent("Last access") { Text(date, format: .dateTime.day().month().year().hour().minute()) }
            }
        }
    }

    @ViewBuilder private var usage: some View {
        let users = model.users(of: repo)
        let installed = model.splashModels(using: repo.id)
        let engines = model.pinningEngines(of: repo)
        SwiftUI.Section("Used By") {
            ForEach(users) { ProcessRow(process: $0, detail: repo.isDownloading ? "Downloading" : "Files open") }
            if let entry = model.library[repo.id] {
                ForEach(LibraryApp.installed, id: \.app) { installed in
                    HStack(spacing: 10) {
                        AppIcon(url: installed.url, size: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(installed.app.name)
                            Text(entry.summary).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            ForEach(installed) { entry in
                HStack(spacing: 10) {
                    AppIcon(url: SplashApp.url, size: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(SplashApp.name)
                        Text(entry.summary(for: repo.id)).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                .help(entry.name)
            }
            ForEach(engines, id: \.self) { engine in
                Label("Pinned by \(engine)", systemImage: "pin")
                    .help("The \(engine) engine keeps its own reference to a revision of this repository.")
            }
            if !model.hasKnownUse(repo) {
                Text("No known app").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var contents: some View {
        SwiftUI.Section("On This Mac") {
            ForEach(repo.variants) { variant in
                VariantRow(variant: variant, share: Double(variant.size) / Double(max(repo.size, 1))) {
                    model.pendingDeletion = PendingDeletion(
                        title: "Delete “\(variant.name)” of \(repo.id.shortName)?",
                        items: [.files(repo.id, paths: Set(variant.paths))]
                    )
                } reveal: {
                    let paths = Set(variant.paths)
                    revealInFinder(repo.revisions.flatMap(\.files).filter { paths.contains($0.path) }.map(\.url))
                }
            }
            if !repo.partials.isEmpty {
                LabeledContent {
                    Text(repo.partials.reduce(0) { $0 + $1.allocated }.bytes).monospacedDigit()
                } label: {
                    Label(repo.isDownloading ? "Downloading" : "Unfinished downloads", systemImage: "arrow.down.circle.dotted")
                }
            }
            if repo.isEmpty {
                Text("Only the file list is cached.").foregroundStyle(.secondary)
            }
            if !repo.brokenFiles.isEmpty {
                Label("\(repo.brokenFiles.count) files are missing. Download the model again to repair it.",
                      systemImage: "exclamationmark.triangle")
            }
        }
    }

    private var available: some View {
        SwiftUI.Section {
            DisclosureGroup("Also on Hugging Face (\(repo.availableVariants.count))", isExpanded: $showsAvailable) {
                ForEach(repo.availableVariants) { variant in
                    LabeledContent(variant.name) { Text(variant.size.bytes).monospacedDigit() }
                        .foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text("From the file list stored with the last download.")
        }
    }

    private var revisions: some View {
        SwiftUI.Section("Revisions") {
            ForEach(repo.revisions) { revision in
                LabeledContent {
                    Text(revision.size.bytes).monospacedDigit()
                } label: {
                    Text(revision.shortCommit).monospaced()
                    Text(revision.hubRefs.isEmpty
                        ? "Added \(revision.modified.formatted(date: .abbreviated, time: .omitted))"
                        : revision.hubRefs.formatted())
                }
                .contextMenu {
                    Button("Show in Finder", systemImage: "folder") { revealInFinder([revision.url]) }
                    Button("Copy Commit", systemImage: "document.on.document") { copyToPasteboard(revision.commit) }
                    Divider()
                    Button("Delete…", systemImage: "trash", role: .destructive) {
                        model.pendingDeletion = PendingDeletion(
                            title: "Delete revision \(revision.shortCommit) of \(repo.id.shortName)?",
                            items: [.revision(repo.id, commit: revision.commit)]
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder private var related: some View {
        let relationships = model.snapshot?.relationships(of: repo.id) ?? []
        let cached = Set(relationships.map { $0.repo.name.lowercased() })
        let missingBases = repo.metadata.baseModels.filter { !cached.contains($0.lowercased()) }
        if !relationships.isEmpty || !missingBases.isEmpty {
            SwiftUI.Section("Related") {
                ForEach(missingBases, id: \.self) { name in
                    Link(destination: RepoID(kind: .model, name: name).webURL) {
                        RelatedRow(name: name, detail: "Base model, not cached", symbol: "safari")
                    }
                    .buttonStyle(.plain)
                }
                ForEach(relationships) { relationship in
                    Button { model.show(relationship.repo) } label: {
                        RelatedRow(name: relationship.repo.name, detail: relationship.kind.title, symbol: "chevron.forward")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct RelatedRow: View {
    let name: String
    let detail: String
    let symbol: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: symbol).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .contentShape(.rect)
        .help(name)
    }
}

private struct VariantRow: View {
    let variant: Variant
    let share: Double
    let delete: () -> Void
    let reveal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(variant.name, systemImage: variant.role.symbol).lineLimit(1)
                Spacer()
                Text(variant.size.bytes).foregroundStyle(.secondary).monospacedDigit()
                Menu("Actions for \(variant.name)", systemImage: "ellipsis") { actions }
                    .labelStyle(.iconOnly)
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .menuIndicator(.hidden)
                    .fixedSize()
            }
            ProgressView(value: min(share, 1)).controlSize(.mini).accessibilityHidden(true)
        }
        .help(variant.paths.joined(separator: "\n"))
        .contextMenu { actions }
    }

    @ViewBuilder private var actions: some View {
        Button("Show in Finder", systemImage: "folder", action: reveal)
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive, action: delete)
    }
}

private extension LibraryEntry {
    var summary: String {
        let kind = role == "drafter" ? "Listed as a draft model" : "Listed in the model library"
        guard let lastLoaded else { return kind }
        return "Last loaded \(lastLoaded.formatted(.relative(presentation: .named)))"
    }
}

private extension SplashModel {
    func summary(for repo: RepoID) -> String {
        draftRepos.contains(repo) ? "Draft model for \(name)" : "Installed as \(name)"
    }
}

private extension Relationship.Kind {
    var title: String {
        switch self {
        case .baseModel: "Base model"
        case .derivative: "Made from this model"
        case .sibling: "Same base model"
        case .similarName: "Similar name"
        case .sharedContent(let bytes): "Shares \(bytes.bytes) of files"
        }
    }
}
