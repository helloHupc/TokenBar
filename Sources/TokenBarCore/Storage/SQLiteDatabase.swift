import Foundation
import SQLite3

public enum SQLiteError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case executeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "SQLite open failed: \(msg)"
        case .prepareFailed(let msg): return "SQLite prepare failed: \(msg)"
        case .stepFailed(let msg): return "SQLite step failed: \(msg)"
        case .executeFailed(let msg): return "SQLite execute failed: \(msg)"
        }
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum SQLiteValue: Sendable {
    case text(String)
    case int(Int64)
    case double(Double)
    case null
}

/// Lightweight, zero-dependency SQLite3 wrapper with bounded page cache and WAL mode.
public actor SQLiteDatabase {
    nonisolated(unsafe) private var db: OpaquePointer?
    public let path: String

    public init(path: String) throws {
        self.path = path
        if path != ":memory:" {
            let parent = URL(fileURLWithPath: path).deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown error"
            sqlite3_close(handle)
            throw SQLiteError.openFailed(msg)
        }
        self.db = handle

        try Self.execRaw(handle, sql: """
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA busy_timeout = 5000;
            PRAGMA cache_size = -2000;
            PRAGMA temp_store = MEMORY;
        """)
        try Self.migrateRaw(handle)
    }

    deinit {
        if let db {
            sqlite3_close_v2(db)
        }
    }

    private static func execRaw(_ db: OpaquePointer?, sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "Unknown error"
            sqlite3_free(errMsg)
            throw SQLiteError.executeFailed(msg)
        }
    }

    private static func migrateRaw(_ db: OpaquePointer?) throws {
        try execRaw(db, sql: """
            CREATE TABLE IF NOT EXISTS daily_model_usage (
                date                  TEXT    NOT NULL,
                agent                 TEXT    NOT NULL,
                model                 TEXT    NOT NULL,
                input_tokens          INTEGER NOT NULL DEFAULT 0,
                output_tokens         INTEGER NOT NULL DEFAULT 0,
                cache_read_tokens     INTEGER NOT NULL DEFAULT 0,
                cache_creation_tokens INTEGER NOT NULL DEFAULT 0,
                other_tokens          INTEGER NOT NULL DEFAULT 0,
                total_tokens          INTEGER NOT NULL DEFAULT 0,
                cost_usd              REAL    NOT NULL DEFAULT 0.0,
                missing_pricing       INTEGER NOT NULL DEFAULT 0,
                updated_at            INTEGER NOT NULL,
                PRIMARY KEY (date, agent, model)
            );

            CREATE INDEX IF NOT EXISTS idx_usage_date  ON daily_model_usage (date);
            CREATE INDEX IF NOT EXISTS idx_usage_agent ON daily_model_usage (agent, date);
            CREATE INDEX IF NOT EXISTS idx_usage_model ON daily_model_usage (model, date);

            CREATE TABLE IF NOT EXISTS sync_state (
                key   TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS pricing_catalog (
                model_key                TEXT PRIMARY KEY,
                model_name               TEXT NOT NULL,
                input_per_million        REAL NOT NULL DEFAULT 0,
                output_per_million       REAL NOT NULL DEFAULT 0,
                cache_read_per_million   REAL NOT NULL DEFAULT 0,
                cache_create_per_million REAL NOT NULL DEFAULT 0
            );
        """)
    }

    public func execute(_ sql: String, bindings: [SQLiteValue] = []) throws {
        guard let db else { throw SQLiteError.executeFailed("Database closed") }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bind(bindings, to: stmt)

        let rc = sqlite3_step(stmt)
        if rc != SQLITE_DONE && rc != SQLITE_ROW {
            throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    public func inTransaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            try body()
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    public func replaceUsage(since: String?, records: [DailyModelUsageRecord]) throws {
        guard let db else { throw SQLiteError.executeFailed("Database closed") }
        try inTransaction {
            if let since {
                try execute("DELETE FROM daily_model_usage WHERE date >= ?;", bindings: [.text(since)])
            } else {
                try execute("DELETE FROM daily_model_usage;")
            }

            let insertSQL = """
                INSERT OR REPLACE INTO daily_model_usage (
                    date, agent, model,
                    input_tokens, output_tokens, cache_read_tokens, cache_creation_tokens,
                    other_tokens, total_tokens, cost_usd, missing_pricing, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK else {
                throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(stmt) }

            for r in records {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                bind([
                    .text(r.date),
                    .text(r.agent),
                    .text(r.model),
                    .int(r.inputTokens),
                    .int(r.outputTokens),
                    .int(r.cacheReadTokens),
                    .int(r.cacheCreationTokens),
                    .int(r.otherTokens),
                    .int(r.totalTokens),
                    .double(r.costUSD),
                    .int(r.missingPricing ? 1 : 0),
                    .int(r.updatedAt)
                ], to: stmt)

                let rc = sqlite3_step(stmt)
                if rc != SQLITE_DONE {
                    throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
                }
            }
        }
        // Keep WAL file truncated so disk & mapped memory stay minimal.
        try? execute("PRAGMA wal_checkpoint(TRUNCATE);")
    }

    public func replacePricingCatalog(_ catalog: PricingCatalog) throws {
        guard let db else { throw SQLiteError.executeFailed("Database closed") }
        try inTransaction {
            try execute("DELETE FROM pricing_catalog;")
            let insertSQL = """
                INSERT OR REPLACE INTO pricing_catalog (
                    model_key, model_name,
                    input_per_million, output_per_million, cache_read_per_million, cache_create_per_million
                ) VALUES (?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK else {
                throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(stmt) }

            for (key, entry) in catalog.entries {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                bind([
                    .text(key),
                    .text(entry.modelName),
                    .double(entry.inputPerMillionUSD),
                    .double(entry.outputPerMillionUSD),
                    .double(entry.cacheReadPerMillionUSD),
                    .double(entry.cacheCreationPerMillionUSD)
                ], to: stmt)
                let rc = sqlite3_step(stmt)
                if rc != SQLITE_DONE {
                    throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
                }
            }
            try setSyncState(String(catalog.updatedAt.timeIntervalSince1970), forKey: "pricing_catalog_updated_at")
            try setSyncState(catalog.sources.joined(separator: " + "), forKey: "pricing_catalog_sources")
            try setSyncState(String(catalog.entries.count), forKey: "pricing_catalog_count")
        }
        try? execute("PRAGMA wal_checkpoint(TRUNCATE);")
        try? execute("PRAGMA shrink_memory;")
    }

    public func lookupPricingCatalog(forModels models: Set<String>) throws -> [String: ModelPriceOverride] {
        guard let db, !models.isEmpty else { return [:] }
        var allCandidates: Set<String> = []
        var candidatesByModel: [String: [String]] = [:]
        for model in models {
            let cands = PricingCatalog.lookupCandidates(for: model)
            candidatesByModel[model] = cands
            for c in cands { allCandidates.insert(c) }
        }
        guard !allCandidates.isEmpty else { return [:] }

        let orderedCandidates = Array(allCandidates)
        let placeholders = Array(repeating: "?", count: orderedCandidates.count).joined(separator: ",")
        let sql = """
            SELECT model_key, model_name,
                   input_per_million, output_per_million, cache_read_per_million, cache_create_per_million
            FROM pricing_catalog
            WHERE model_key IN (\(placeholders));
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bind(orderedCandidates.map { .text($0) }, to: stmt)

        var hitsByKey: [String: ModelPriceOverride] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let key = columnText(stmt, 0)
            hitsByKey[key] = ModelPriceOverride(
                modelName: columnText(stmt, 1),
                inputPerMillionUSD: sqlite3_column_double(stmt, 2),
                outputPerMillionUSD: sqlite3_column_double(stmt, 3),
                cacheReadPerMillionUSD: sqlite3_column_double(stmt, 4),
                cacheCreationPerMillionUSD: sqlite3_column_double(stmt, 5)
            )
        }

        var resolved: [String: ModelPriceOverride] = [:]
        for (model, cands) in candidatesByModel {
            for c in cands {
                if let hit = hitsByKey[c] {
                    resolved[model] = hit
                    break
                }
            }
        }
        return resolved
    }

    public func pricingCatalogMetadata() throws -> PricingCatalogMetadata? {
        guard let countRaw = try getSyncState(forKey: "pricing_catalog_count"),
              let count = Int(countRaw), count > 0 else {
            return nil
        }
        let updatedAt: Date
        if let tsRaw = try getSyncState(forKey: "pricing_catalog_updated_at"), let ts = Double(tsRaw) {
            updatedAt = Date(timeIntervalSince1970: ts)
        } else {
            updatedAt = Date()
        }
        let sources = (try getSyncState(forKey: "pricing_catalog_sources")) ?? ""
        return PricingCatalogMetadata(updatedAt: updatedAt, sourcesSummary: sources, modelCount: count)
    }

    public func shrinkMemory() {
        try? execute("PRAGMA wal_checkpoint(PASSIVE);")
        try? execute("PRAGMA shrink_memory;")
    }

    public func fetchUsageRecords(from startDate: String, to endDate: String) throws -> [DailyModelUsageRecord] {
        guard let db else { throw SQLiteError.executeFailed("Database closed") }
        let sql = """
            SELECT date, agent, model,
                   input_tokens, output_tokens, cache_read_tokens, cache_creation_tokens,
                   other_tokens, total_tokens, cost_usd, missing_pricing, updated_at
            FROM daily_model_usage
            WHERE date >= ? AND date <= ?
            ORDER BY date ASC, total_tokens DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bind([.text(startDate), .text(endDate)], to: stmt)

        var rows: [DailyModelUsageRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(
                DailyModelUsageRecord(
                    date: columnText(stmt, 0),
                    agent: columnText(stmt, 1),
                    model: columnText(stmt, 2),
                    inputTokens: sqlite3_column_int64(stmt, 3),
                    outputTokens: sqlite3_column_int64(stmt, 4),
                    cacheReadTokens: sqlite3_column_int64(stmt, 5),
                    cacheCreationTokens: sqlite3_column_int64(stmt, 6),
                    otherTokens: sqlite3_column_int64(stmt, 7),
                    totalTokens: sqlite3_column_int64(stmt, 8),
                    costUSD: sqlite3_column_double(stmt, 9),
                    missingPricing: sqlite3_column_int64(stmt, 10) != 0,
                    updatedAt: sqlite3_column_int64(stmt, 11)
                )
            )
        }
        return rows
    }

    public func fetchUnpricedModels(limit: Int = 50) throws -> [String] {
        guard let db else { throw SQLiteError.executeFailed("Database closed") }
        let sql = """
            SELECT model, SUM(total_tokens) AS tot
            FROM daily_model_usage
            WHERE missing_pricing = 1
            GROUP BY model
            ORDER BY tot DESC
            LIMIT ?;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bind([.int(Int64(limit))], to: stmt)

        var models: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            models.append(columnText(stmt, 0))
        }
        return models
    }

    public func rowCount() throws -> Int64 {
        guard let db else { throw SQLiteError.executeFailed("Database closed") }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM daily_model_usage;", -1, &stmt, nil) == SQLITE_OK else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return sqlite3_column_int64(stmt, 0)
        }
        return 0
    }

    public func getSyncState(forKey key: String) throws -> String? {
        guard let db else { throw SQLiteError.executeFailed("Database closed") }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT value FROM sync_state WHERE key = ?;", -1, &stmt, nil) == SQLITE_OK else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        bind([.text(key)], to: stmt)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return columnText(stmt, 0)
        }
        return nil
    }

    public func setSyncState(_ value: String, forKey key: String) throws {
        try execute(
            "INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?);",
            bindings: [.text(key), .text(value)]
        )
    }

    public func databaseFileSizeBytes() -> Int64 {
        guard path != ":memory:" else { return 0 }
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private func bind(_ values: [SQLiteValue], to stmt: OpaquePointer?) {
        for (idx, val) in values.enumerated() {
            let pos = Int32(idx + 1)
            switch val {
            case .text(let str):
                sqlite3_bind_text(stmt, pos, str, -1, sqliteTransient)
            case .int(let num):
                sqlite3_bind_int64(stmt, pos, num)
            case .double(let num):
                sqlite3_bind_double(stmt, pos, num)
            case .null:
                sqlite3_bind_null(stmt, pos)
            }
        }
    }

    private func columnText(_ stmt: OpaquePointer?, _ idx: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: cStr)
    }
}
