import CacheKit
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 300)
        } detail: {
            detail
        }
        .task(id: model.location) { await model.monitor() }
        .onOpenURL { if let link = AppLink($0) { model.open(link) } }
        .sheet(item: $model.pendingDeletion) { DeletionSheet(pending: $0) }
        .alert("Couldn’t Delete", isPresented: Binding { model.failure != nil } set: { if !$0 { model.failure = nil } }) {
        } message: {
            Text(model.failure ?? "")
        }
    }

    @ViewBuilder private var detail: some View {
        if let problem = model.problem {
            ContentUnavailableView {
                Label("No Cache Found", systemImage: "externaldrive.badge.questionmark")
            } description: {
                Text(problem)
            } actions: {
                SettingsLink { Text("Choose Folder…") }
            }
        } else if model.snapshot == nil {
            ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch model.section ?? .overview {
            case .overview: OverviewView()
            case .cleanup: CleanupView()
            case let section: RepoListView(section: section)
            }
        }
    }
}

private struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List(selection: $model.section) {
            Label("Overview", systemImage: "square.grid.2x2").tag(Section.overview)

            SwiftUI.Section("Library") {
                row("All", "square.stack", .all)
                ForEach(RepoKind.allCases, id: \.self) { kind in
                    if !model.repos(in: .kind(kind)).isEmpty { row(kind.pluralTitle, kind.symbol, .kind(kind)) }
                }
            }
            if ModelType.allCases.contains(where: { !model.repos(in: .type($0)).isEmpty }) {
                SwiftUI.Section("Type") {
                    ForEach(ModelType.allCases, id: \.self) { type in
                        if !model.repos(in: .type(type)).isEmpty { row(type.shortTitle, type.symbol, .type(type)) }
                    }
                    if !model.repos(in: .mixtureOfExperts).isEmpty {
                        row("Mixture of Experts", "circle.grid.3x3", .mixtureOfExperts)
                    }
                }
            }
            SwiftUI.Section("Used By") {
                row("Open Now", "bolt", .inUse)
                if !model.library.isEmpty { row(LibraryApp.title, "books.vertical", .library) }
                if !model.splashModels.isEmpty { row(SplashApp.name, "drop", .splash) }
                if !model.repos(in: .other).isEmpty { row("Other", "questionmark.circle", .other) }
            }
            SwiftUI.Section("Maintenance") {
                Label("Clean Up", systemImage: "sparkles")
                    .badge(model.reclaimable > 0 ? Text(model.reclaimable.bytes) : nil)
                    .tag(Section.cleanup)
            }
        }
        .safeAreaInset(edge: .bottom) { footer }
    }

    private func row(_ title: String, _ symbol: String, _ section: Section) -> some View {
        Label(title, systemImage: symbol).badge(model.repos(in: section).count).tag(section)
    }

    @ViewBuilder private var footer: some View {
        if let snapshot = model.snapshot {
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.totalSize.bytes).font(.headline).monospacedDigit()
                if let free = model.volumeFree { Text("\(free.bytes) available").font(.caption).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Cache size")
        }
    }
}
