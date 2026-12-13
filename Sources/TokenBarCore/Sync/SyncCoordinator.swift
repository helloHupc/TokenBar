import Foundation

public struct SyncOutcome: Sendable {
    public let didRunCollector: Bool
    public let wasFullSync: Bool
    public let recordsUpserted: Int
    public let durationSeconds: Double
    public let collectorInfo: CollectorInfo?
    public let syncedAt: Date

    public init(
        didRunCollector: Bool,
        wasFullSync: Bool,
        recordsUpserted: Int,
        durationSeconds: Double,
        collectorInfo: CollectorInfo?,
        syncedAt: Date
    ) {
        self.didRunCollector = didRunCollector
        self.wasFullSync = wasFullSync
        self.recordsUpserted = recordsUpserted
        self.durationSeconds = durationSeconds
        self.collectorInfo = collectorInfo
        self.syncedAt = syncedAt
    }
}

/// Coordinates incremental vs full backfill syncs with deduplication, cooldown, and directory dirty checks.
public actor SyncCoordinator {
    private let database: SQLiteDatabase
    private let detector: DirectoryChangeDetector
    private var collectorFactory: @Sendable () -> any UsageCollector
    private var activeTask: Task<SyncOutcome, Error>?
    private var lastAttemptDate: Date?
    private var lastSyncedDate: Date?
    private var lastFingerprint: String?

    public init(
        database: SQLiteDatabase,
        detector: DirectoryChangeDetector = DirectoryChangeDetector(),
        collectorFactory: @escaping @Sendable () -> any UsageCollector
    ) {
        self.database = database
        self.detector = detector
        self.collectorFactory = collectorFactory
    }

    public func updateCollectorFactory(_ factory: @escaping @Sendable () -> any UsageCollector) {
        self.collectorFactory = factory
    }

    public func resolvedCollectorInfo() -> CollectorInfo? {
        collectorFactory().resolveInfo()
    }

    public func lastSyncTimestamp() async -> Date? {
        if let lastSyncedDate { return lastSyncedDate }
        if let raw = try? await database.getSyncState(forKey: "last_sync_at"),
           let ts = Double(raw) {
            let d = Date(timeIntervalSince1970: ts)
            self.lastSyncedDate = d
            return d
        }
        return nil
    }

    /// Triggers a sync:
    /// - `forceFull`: re-scans entire history and replaces SQLite rows.
    /// - `ignoreDirtyCheck`: forces a recent-window delta sync even if directory fingerprint matches.
    /// - Otherwise: performs first-time backfill if DB is empty, or skips completely if nothing changed / within cooldown.
    public func sync(
        forceFull: Bool = false,
        ignoreDirtyCheck: Bool = false,
        cooldownSeconds: Int = 30
    ) async throws -> SyncOutcome {
        if let activeTask {
            return try await activeTask.value
        }

        let task = Task<SyncOutcome, Error>(priority: .utility) {
            try await self.performSync(
                forceFull: forceFull,
                ignoreDirtyCheck: ignoreDirtyCheck,
                cooldownSeconds: cooldownSeconds
            )
        }
        self.activeTask = task
        defer { self.activeTask = nil }
        return try await task.value
    }

    private func performSync(
        forceFull: Bool,
        ignoreDirtyCheck: Bool,
        cooldownSeconds: Int
    ) async throws -> SyncOutcome {
        let now = Date()
        let existingRowCount = (try? await database.rowCount()) ?? 0
        let hasCompletedFullSync = (try? await database.getSyncState(forKey: "last_full_sync_at")) != nil
        let needsFullBackfill = forceFull || existingRowCount == 0 || !hasCompletedFullSync

        let currentFingerprint = detector.computeFingerprint()
        if !needsFullBackfill && !ignoreDirtyCheck {
            if let lastAttemptDate,
               now.timeIntervalSince(lastAttemptDate) < Double(max(5, cooldownSeconds)) {
                return SyncOutcome(
                    didRunCollector: false,
                    wasFullSync: false,
                    recordsUpserted: 0,
                    durationSeconds: 0,
                    collectorInfo: resolvedCollectorInfo(),
                    syncedAt: await lastSyncTimestamp() ?? now
                )
            }

            let savedFP: String?
            if let lastFingerprint {
                savedFP = lastFingerprint
            } else {
                savedFP = try? await database.getSyncState(forKey: "dir_fingerprint")
            }

            // Also force a delta check if the local calendar day rolled over since the last sync.
            let lastSync = await lastSyncTimestamp()
            let dayRolledOver: Bool
            if let lastSync {
                dayRolledOver = !Calendar.current.isDate(lastSync, inSameDayAs: now)
            } else {
                dayRolledOver = true
            }

            if !dayRolledOver, let savedFP, savedFP == currentFingerprint {
                self.lastAttemptDate = now
                return SyncOutcome(
                    didRunCollector: false,
                    wasFullSync: false,
                    recordsUpserted: 0,
                    durationSeconds: 0,
                    collectorInfo: resolvedCollectorInfo(),
                    syncedAt: lastSync ?? now
                )
            }
        }

        let collector = collectorFactory()
        let sinceDate: String?
        if needsFullBackfill {
            sinceDate = nil
        } else {
            // Rolling 2-day window (yesterday + today) safely covers midnight/timezone boundaries
            // while keeping historical days frozen in SQLite.
            let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now
            sinceDate = DateStringCodec.format(yesterday)
        }

        let batch = try await collector.collectDailyUsage(sinceDate: sinceDate, offline: true)
        try await database.replaceUsage(since: sinceDate, records: batch.records)

        let doneAt = Date()
        let tsString = String(doneAt.timeIntervalSince1970)
        try await database.setSyncState(tsString, forKey: "last_sync_at")
        if needsFullBackfill {
            try await database.setSyncState(tsString, forKey: "last_full_sync_at")
        }
        try await database.setSyncState(currentFingerprint, forKey: "dir_fingerprint")

        self.lastAttemptDate = doneAt
        self.lastSyncedDate = doneAt
        self.lastFingerprint = currentFingerprint

        return SyncOutcome(
            didRunCollector: true,
            wasFullSync: needsFullBackfill,
            recordsUpserted: batch.records.count,
            durationSeconds: batch.durationSeconds,
            collectorInfo: batch.collectorInfo,
            syncedAt: doneAt
        )
    }
}
