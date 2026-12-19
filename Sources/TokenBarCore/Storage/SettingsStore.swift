import Foundation

/// Persists user preferences and custom model pricing overrides under ~/Library/Application Support/TokenBar/.
public final class SettingsStore: @unchecked Sendable {
    public let baseDirectory: URL
    private let preferencesURL: URL
    private let pricingURL: URL
    private let catalogURL: URL
    private let lock = NSLock()

    public static var defaultBaseDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("TokenBar", isDirectory: true)
    }

    public init(baseDirectory: URL = SettingsStore.defaultBaseDirectory) {
        self.baseDirectory = baseDirectory
        self.preferencesURL = baseDirectory.appendingPathComponent("preferences.json")
        self.pricingURL = baseDirectory.appendingPathComponent("pricing_overrides.json")
        self.catalogURL = baseDirectory.appendingPathComponent("pricing_catalog.json")
        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    public var databasePath: String {
        baseDirectory.appendingPathComponent("usage.db").path
    }

    public func loadPreferences() -> AppPreferences {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: preferencesURL),
              let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return decoded
    }

    public func savePreferences(_ prefs: AppPreferences) throws {
        lock.lock()
        defer { lock.unlock() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(prefs)
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try data.write(to: preferencesURL, options: .atomic)
    }

    public func loadPricingOverrides() -> [String: ModelPriceOverride] {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: pricingURL),
              let list = try? JSONDecoder().decode([ModelPriceOverride].self, from: data) else {
            return [:]
        }
        var dict: [String: ModelPriceOverride] = [:]
        for item in list {
            dict[item.modelName] = item
        }
        return dict
    }

    public func savePricingOverrides(_ overrides: [String: ModelPriceOverride]) throws {
        lock.lock()
        defer { lock.unlock() }
        let sortedList = overrides.values.sorted { $0.modelName < $1.modelName }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(sortedList)
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try data.write(to: pricingURL, options: .atomic)
    }

    public func loadPricingCatalog() -> PricingCatalog? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: catalogURL),
              let decoded = try? JSONDecoder().decode(PricingCatalog.self, from: data) else {
            return nil
        }
        return decoded
    }

    public func savePricingCatalog(_ catalog: PricingCatalog) throws {
        lock.lock()
        defer { lock.unlock() }
        let encoder = JSONEncoder()
        let data = try encoder.encode(catalog)
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try data.write(to: catalogURL, options: .atomic)
    }

    public func removeLegacyPricingCatalogFile() {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: catalogURL)
    }
}
