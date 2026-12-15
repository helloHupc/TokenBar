import AppKit
import Foundation
import Observation
import ServiceManagement
import TokenBarCore
import UniformTypeIdentifiers

enum PopoverScreen: Equatable {
    case dashboard
    case settings(prefillPricingModel: String? = nil)
}

@MainActor
@Observable
final class AppViewModel {
    // Active UI state
    var screen: PopoverScreen = .dashboard
    var filter: UsageQueryFilter = UsageQueryFilter(preset: .today)
    var breakdownMode: BreakdownMode = .byAgent
    var snapshot: UsageDashboardSnapshot = .empty
    var todayTotals: UsageTotals = .empty
    var collapsedAgents: Set<String> = []
    var selectedChartDate: String?
    /// Which custom date picker calendar is currently expanded inline ("start", "end", or nil).
    var expandedCustomDateEditor: String?
    /// Month currently displayed in the custom inline calendar.
    var displayedCalendarMonth: Date = Date()
    var didCopyDiagnostics: Bool = false

    // Settings form draft state (stored here for CommandLineTools-only SwiftUI compatibility without @State macro)
    var pricingModelNameInput: String = ""
    var pricingInputText: String = ""
    var pricingOutputText: String = ""
    var pricingCacheReadText: String = ""
    var pricingCacheWriteText: String = ""
    var customPathInput: String = ""

    // Sync & status metadata
    var isSyncing: Bool = false
    var lastSyncDate: Date?
    var lastSyncDurationSeconds: Double?
    var lastErrorMessage: String?
    var collectorInfo: CollectorInfo?
    var databaseSizeBytes: Int64 = 0
    var totalStoredRows: Int64 = 0
    var unpricedModels: [String] = []

    // Persisted settings & custom pricing
    var preferences: AppPreferences
    var pricingOverrides: [String: ModelPriceOverride]
    var pricingCatalog: PricingCatalog?
    var isUpdatingPricingCatalog: Bool = false
    var pricingCatalogStatusText: String?
    var launchAtLoginEnabled: Bool = false
    var launchAtLoginAvailable: Bool = false

    // Callback so StatusBarController updates title immediately
    var onStatusBarNeedsUpdate: (() -> Void)?

    private let settingsStore: SettingsStore
    private let database: SQLiteDatabase
    private let repository: UsageRepository
    private let syncCoordinator: SyncCoordinator
    private var backgroundTimer: Timer?
    private var reloadTask: Task<Void, Never>?

    init() throws {
        let store = SettingsStore()
        self.settingsStore = store
        let loadedPrefs = store.loadPreferences()
        self.preferences = loadedPrefs
        self.pricingOverrides = store.loadPricingOverrides()
        self.pricingCatalog = store.loadPricingCatalog()

        let db = try SQLiteDatabase(path: store.databasePath)
        self.database = db
        self.repository = UsageRepository(database: db)
        self.syncCoordinator = SyncCoordinator(database: db) {
            CCUsageCollector(
                sourcePreference: loadedPrefs.collectorSource,
                customPath: loadedPrefs.customCCUsagePath
            )
        }

        refreshLaunchAtLoginState()
        configureBackgroundTimer()
    }

    func bootstrap() {
        Task {
            self.collectorInfo = await syncCoordinator.resolvedCollectorInfo()
            self.lastSyncDate = await syncCoordinator.lastSyncTimestamp()
            await reloadFromDatabase()
            await syncIfNeeded(forceFull: false, ignoreDirtyCheck: false)
        }
    }

    func popoverDidOpen() {
        Task {
            await reloadFromDatabase()
            await syncIfNeeded(forceFull: false, ignoreDirtyCheck: false)
        }
    }

    func applyFilterChange(_ mutate: (inout UsageQueryFilter) -> Void) {
        let oldRange = filter.resolvedDateRange()
        mutate(&filter)
        if filter.resolvedDateRange() != oldRange {
            selectedChartDate = nil
        }
        scheduleReloadFromDatabase()
    }

    func clearFilters() {
        filter.selectedAgents.removeAll()
        filter.selectedModel = nil
        filter.modelSearchText = ""
        scheduleReloadFromDatabase()
    }

    func selectSingleDay(_ dateString: String) {
        guard let parsed = DateStringCodec.parse(dateString) else { return }
        filter.preset = .custom
        filter.customStartDate = parsed
        filter.customEndDate = parsed
        scheduleReloadFromDatabase()
    }

    func scheduleReloadFromDatabase() {
        reloadTask?.cancel()
        reloadTask = Task {
            await reloadFromDatabase()
        }
    }

    func reloadFromDatabase() async {
        do {
            let currentFilter = self.filter
            let currentOverrides = self.pricingOverrides
            let currentCatalog = self.pricingCatalog
            async let snapTask = repository.queryDashboard(
                filter: currentFilter,
                pricingOverrides: currentOverrides,
                pricingCatalog: currentCatalog
            )
            async let todayTask = repository.todayQuickSummary(
                pricingOverrides: currentOverrides,
                pricingCatalog: currentCatalog
            )
            async let unpricedTask = database.fetchUnpricedModels()
            async let countTask = database.rowCount()
            async let sizeTask = database.databaseFileSizeBytes()

            let (snap, today, rawUnpriced, rows, dbBytes) = try await (snapTask, todayTask, unpricedTask, countTask, sizeTask)
            self.snapshot = snap
            self.todayTotals = today
            self.unpricedModels = rawUnpriced.filter { model in
                currentOverrides[model] == nil && currentCatalog?.lookup(modelName: model) == nil
            }
            self.totalStoredRows = rows
            self.databaseSizeBytes = dbBytes
            onStatusBarNeedsUpdate?()
        } catch {
            self.lastErrorMessage = error.localizedDescription
        }
    }

    func updateOnlinePricingCatalog() async {
        guard !isUpdatingPricingCatalog else { return }
        isUpdatingPricingCatalog = true
        pricingCatalogStatusText = "正在拉取 LiteLLM / OpenRouter 最新价格表…"
        defer { isUpdatingPricingCatalog = false }

        do {
            let catalog = try await PricingCatalogUpdater.fetchLatestCatalog()
            try settingsStore.savePricingCatalog(catalog)
            self.pricingCatalog = catalog
            self.pricingCatalogStatusText = "已更新 \(catalog.modelCount) 条单价（\(catalog.sources.joined(separator: " + "))）"
            await reloadFromDatabase()
        } catch {
            self.pricingCatalogStatusText = error.localizedDescription
        }
    }

    func syncIfNeeded(forceFull: Bool = false, ignoreDirtyCheck: Bool = false) async {
        guard !isSyncing else { return }
        isSyncing = true
        if ignoreDirtyCheck || forceFull {
            lastErrorMessage = nil
        }
        defer { isSyncing = false }

        do {
            let outcome = try await syncCoordinator.sync(
                forceFull: forceFull,
                ignoreDirtyCheck: ignoreDirtyCheck,
                cooldownSeconds: preferences.autoSyncCooldownSeconds
            )
            self.lastSyncDate = outcome.syncedAt
            if outcome.didRunCollector {
                self.lastSyncDurationSeconds = outcome.durationSeconds
                self.collectorInfo = outcome.collectorInfo
                self.lastErrorMessage = nil
                await reloadFromDatabase()
            } else if self.collectorInfo == nil {
                self.collectorInfo = outcome.collectorInfo
            }
        } catch {
            self.lastErrorMessage = error.localizedDescription
        }
    }

    func updatePreferences(_ mutate: (inout AppPreferences) -> Void) {
        mutate(&preferences)
        do {
            try settingsStore.savePreferences(preferences)
        } catch {
            lastErrorMessage = "保存设置失败: \(error.localizedDescription)"
        }

        let prefsCopy = preferences
        Task {
            await syncCoordinator.updateCollectorFactory {
                CCUsageCollector(
                    sourcePreference: prefsCopy.collectorSource,
                    customPath: prefsCopy.customCCUsagePath
                )
            }
            self.collectorInfo = await syncCoordinator.resolvedCollectorInfo()
        }

        configureBackgroundTimer()
        onStatusBarNeedsUpdate?()
    }

    func savePriceOverride(_ override: ModelPriceOverride) {
        let trimmed = override.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var normalized = override
        normalized.modelName = trimmed
        pricingOverrides[trimmed] = normalized
        persistPricingOverrides()
        scheduleReloadFromDatabase()
    }

    func removePriceOverride(modelName: String) {
        pricingOverrides.removeValue(forKey: modelName)
        persistPricingOverrides()
        scheduleReloadFromDatabase()
    }

    private func persistPricingOverrides() {
        do {
            try settingsStore.savePricingOverrides(pricingOverrides)
        } catch {
            lastErrorMessage = "保存自定义价格失败: \(error.localizedDescription)"
        }
    }

    func statusBarTitleText() -> String {
        switch preferences.statusBarDisplayMode {
        case .iconOnly:
            return ""
        case .todayTokens:
            return todayTotals.totalTokens > 0
                ? " \(UsageFormatters.formatTokens(todayTotals.totalTokens))"
                : " 0"
        case .todayCost:
            return " \(UsageFormatters.formatCostUSD(todayTotals.costUSD))"
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard launchAtLoginAvailable else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginState()
        } catch {
            lastErrorMessage = "设置开机自启失败: \(error.localizedDescription)"
            refreshLaunchAtLoginState()
        }
    }

    private func refreshLaunchAtLoginState() {
        // SMAppService only works when launched from a proper .app bundle.
        let isBundledApp = Bundle.main.bundleURL.pathExtension == "app"
        launchAtLoginAvailable = isBundledApp
        if isBundledApp {
            let status = SMAppService.mainApp.status
            launchAtLoginEnabled = (status == .enabled)
        } else {
            launchAtLoginEnabled = false
        }
    }

    private func configureBackgroundTimer() {
        backgroundTimer?.invalidate()
        backgroundTimer = nil

        // Only run background dirty-check timer when user opted in AND status bar actually displays live numbers.
        guard preferences.autoSyncEnabled, preferences.statusBarDisplayMode != .iconOnly else {
            return
        }

        let interval = TimeInterval(max(60, preferences.autoSyncCooldownSeconds))
        backgroundTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.syncIfNeeded(forceFull: false, ignoreDirtyCheck: false)
            }
        }
        backgroundTimer?.tolerance = min(15, interval * 0.2)
    }

    func exportCurrentViewAsCSV() {
        Task {
            do {
                let csv = try await repository.exportCSV(
                    filter: filter,
                    pricingOverrides: pricingOverrides,
                    pricingCatalog: pricingCatalog
                )
                let range = filter.resolvedDateRange()
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.commaSeparatedText]
                panel.nameFieldStringValue = "tokenbar-\(range.start)-to-\(range.end).csv"
                panel.canCreateDirectories = true
                NSApp.activate(ignoringOtherApps: true)
                if panel.runModal() == .OK, let url = panel.url {
                    try csv.write(to: url, atomically: true, encoding: .utf8)
                }
            } catch {
                lastErrorMessage = "导出 CSV 失败: \(error.localizedDescription)"
            }
        }
    }

    func revealDataDirectoryInFinder() {
        NSWorkspace.shared.open(settingsStore.baseDirectory)
    }
}
