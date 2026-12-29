import AppKit
import CacheKit
import Observation
import WidgetKit

/// What the main window shows.
enum Section: Hashable {
    case overview
    case all
    case kind(RepoKind)
    case type(ModelType)
    case mixtureOfExperts
    case inUse
    case library
    case splash
    /// Repositories no known app uses.
    case other
    case cleanup
}

/// A deletion the user still has to confirm.
struct PendingDeletion: Identifiable {
    let id = UUID()
    let title: String
    let items: Set<DeletionItem>
}

@Observable
final class AppModel {
    // MARK: State

    private(set) var location: CacheLocation
    private(set) var snapshot: CacheSnapshot?
    private(set) var problem: String?
    /// Processes that use repositories.
    private(set) var processes: [ProcessUsage] = []
    private(set) var library: [RepoID: LibraryEntry] = [:]
    private(set) var splashModels: [SplashModel] = []
    private(set) var suggestions: [CleanupSuggestion] = []
    private(set) var isDeleting = false
    private(set) var volumeFree: Int64?

    var section: Section? = .overview
    var selection: Set<RepoID> = []
    var showsInspector = true
    var pendingDeletion: PendingDeletion?
    var failure: String?

    @ObservationIgnored private let metadataReader = MetadataReader()
    @ObservationIgnored private let lmStudio = LMStudioLibrary.standard()
    @ObservationIgnored private let splash = SplashLibrary.standard()
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var needsAnotherRefresh = false
    @ObservationIgnored private var isTransferCacheBusy = false

    /// What the widgets were last told to show.
    @ObservationIgnored private var widgetSummary: CacheSummary?
    @ObservationIgnored private var widgetTask: Task<Void, Never>?

    private static let locationKey = CacheLocation.chosenFolderKey

    init() {
        location = Self.storedLocation() ?? .standard()
    }

    var repos: [Repo] { snapshot?.repos ?? [] }

    // MARK: Refreshing

    /// Rescans soon. Requests during a scan are combined into one that follows it.
    func refresh() {
        guard refreshTask == nil else {
            needsAnotherRefresh = true
            return
        }
        refreshTask = Task {
            repeat {
                needsAnotherRefresh = false
                await rescan()
            } while needsAnotherRefresh
            refreshTask = nil
        }
    }

    /// Follows changes on disk and, less often, which processes use the cache.
    func monitor() async {
        refresh()
        async let files: Void = followFiles()
        async let usage: Void = followProcesses()
        _ = await (files, usage)
    }

    private func followFiles() async {
        for await _ in FolderMonitor.changes(in: location.hub) {
            refresh()
            // Downloads write constantly; a slow pace is enough for the display.
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func followProcesses() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(15))
            if NSApp.isActive { await updateProcesses() }
        }
    }

    private func rescan() async {
        let location = location, reader = metadataReader, lmStudio = lmStudio, splash = splash
        let result = await Self.inBackground { () -> Result<(CacheSnapshot, [LibraryEntry], [SplashModel], Int64?), any Error> in
            Result {
                let snapshot = try CacheScanner(location: location, metadataReader: reader).scan()
                return (snapshot, lmStudio.entries(hub: location.hub), splash.models(hub: location.hub), location.volumeFree)
            }
        }
        guard location == self.location else { return }
        switch result {
        case .success(let (newSnapshot, entries, installed, free)):
            snapshot = newSnapshot
            library = Dictionary(entries.map { ($0.repo, $0) }) { first, _ in first }
            splashModels = installed
            volumeFree = free
            problem = nil
            selection = selection.filter { newSnapshot.repo($0) != nil }
            updateSuggestions()
            await updateProcesses()
        case .failure:
            snapshot = nil
            problem = "There is no Hugging Face cache at \(location.hub.path(percentEncoded: false))."
        }
        updateWidgets()
    }

    /// Widgets scan on their own schedule; this makes them follow changes sooner. A download changes
    /// the sizes with every scan, so requests within a minute are combined.
    private func updateWidgets() {
        let summary = snapshot.map(CacheSummary.init)
        guard summary != widgetSummary, widgetTask == nil else { return }
        widgetSummary = summary
        WidgetCenter.shared.reloadAllTimelines()
        widgetTask = Task {
            try? await Task.sleep(for: .seconds(60))
            widgetTask = nil
            updateWidgets()
        }
    }

    private func updateProcesses() async {
        guard let snapshot else { return }
        let targets = snapshot.repos.reduce(into: Set<FileIdentity>()) { $0.formUnion($1.identities) }
        let scanner = processScanner
        let transferFiles = snapshot.transferCacheIdentities
        let found = await Self.inBackground { scanner.scan(for: targets.union(transferFiles)) }
        isTransferCacheBusy = found.contains { !$0.identities.isDisjoint(with: transferFiles) }
        let users = found.filter { !$0.identities.isDisjoint(with: targets) }
        if users != processes { processes = users }
        updateSuggestions()
    }

    private func updateSuggestions() {
        guard let snapshot else { return suggestions = [] }
        let busy = Set(snapshot.repos.filter { !users(of: $0).isEmpty }.map(\.id))
        suggestions = snapshot.cleanupSuggestions(busy: busy, isTransferCacheBusy: isTransferCacheBusy)
    }

    private var processScanner: ProcessScanner { ProcessScanner(helperFolder: lmStudio.home) }

    @concurrent private nonisolated static func inBackground<T: Sendable>(_ work: @Sendable () -> T) async -> T { work() }

    // MARK: Queries

    func repos(in section: Section) -> [Repo] {
        switch section {
        case .overview, .all, .cleanup: repos
        case .kind(let kind): repos.filter { $0.id.kind == kind }
        case .type(let type): repos.filter { $0.metadata.type == type }
        case .mixtureOfExperts: repos.filter(\.metadata.isMixtureOfExperts)
        case .inUse: repos.filter { !users(of: $0).isEmpty }
        case .library: repos.filter { library[$0.id] != nil }
        case .splash: repos.filter { !splashModels(using: $0.id).isEmpty }
        case .other: repos.filter { !hasKnownUse($0) }
        }
    }

    /// Whether a running process, LM Studio, Splash or an engine's pin explains why the repository is here.
    func hasKnownUse(_ repo: Repo) -> Bool {
        !users(of: repo).isEmpty || library[repo.id] != nil || !splashModels(using: repo.id).isEmpty
            || !pinningEngines(of: repo).isEmpty
    }

    /// Engines that pin a revision with a ref of their own. Splash pins everything it installs,
    /// so its pin says something only if the installation is gone.
    func pinningEngines(of repo: Repo) -> [String] {
        let installed = !splashModels(using: repo.id).isEmpty
        return Set(repo.revisions.flatMap(\.refs).compactMap { RefNamespace(ref: $0)?.name })
            .filter { !installed || $0 != "splash" }.sorted()
    }

    func users(of repo: Repo) -> [ProcessUsage] {
        guard !processes.isEmpty else { return [] }
        let identities = repo.identities
        return processes.filter { !$0.identities.isDisjoint(with: identities) }
    }

    func splashModels(using repo: RepoID) -> [SplashModel] { splashModels.filter { $0.uses(repo) } }

    /// Names of the Splash models that lose a file they need.
    func splashModels(brokenBy plan: DeletionPlan) -> [String] {
        Set(splashModels.filter { $0.isBroken(by: plan, hub: location.hub) }.map(\.name)).sorted()
    }

    /// Bytes a safe cleanup would free.
    var reclaimable: Int64 {
        snapshot?.plan(for: suggestions.filter(\.reason.isSafe).flatMap(\.candidates).map(\.item)).freedBytes ?? 0
    }

    // MARK: Actions

    func show(_ id: RepoID) {
        if section == .overview || section == .cleanup || !repos(in: section ?? .all).contains(where: { $0.id == id }) {
            section = .all
        }
        selection = [id]
        showsInspector = true
    }

    func open(_ link: AppLink) {
        switch link {
        case .overview: section = .overview
        case .repo(let id): show(id)
        }
    }

    func requestDeletion(of ids: Set<RepoID>) {
        guard let first = ids.first else { return }
        let title = ids.count == 1 ? "Delete “\(first.name)”?" : "Delete \(ids.count) repositories?"
        pendingDeletion = PendingDeletion(title: title, items: Set(ids.map(DeletionItem.repo)))
    }

    func delete(_ pending: PendingDeletion) {
        guard !isDeleting else { return }
        isDeleting = true
        let cleaner = CacheCleaner(scanner: CacheScanner(location: location, metadataReader: metadataReader)) { [processScanner] in
            processScanner.scan(for: $0)
        }
        Task {
            let result = await Self.inBackground { Result { try cleaner.delete(pending.items) } }
            isDeleting = false
            pendingDeletion = nil
            if case .failure(let error) = result { failure = Self.describe(error) }
            refresh()
        }
    }

    private static func describe(_ error: any Error) -> String {
        switch error {
        case DeletionError.inUse(let names):
            "The files are open in \(Set(names).sorted().formatted()). Quit it or unload the model, then try again. Nothing was deleted."
        case DeletionError.downloading(let id):
            "“\(id.name)” is being downloaded. Nothing was deleted."
        case DeletionError.outsideCache(let url):
            "“\(url.path(percentEncoded: false))” leads out of the cache folder, so it was left alone."
        case DeletionError.failed(let path, let reason):
            "“\(path)” could not be removed: \(reason)"
        default:
            error.localizedDescription
        }
    }

    // MARK: Location

    var usesCustomLocation: Bool { UserDefaults.standard.string(forKey: Self.locationKey) != nil }

    /// Pass `nil` to return to the standard location.
    func setLocation(_ hub: URL?) {
        UserDefaults.standard.set(hub?.path(percentEncoded: false), forKey: Self.locationKey)
        location = Self.storedLocation() ?? .standard()
        snapshot = nil
        selection = []
        processes = []
        refresh()
    }

    private static func storedLocation() -> CacheLocation? {
        UserDefaults.standard.string(forKey: locationKey).map(CacheLocation.init(chosenFolder:))
    }
}
