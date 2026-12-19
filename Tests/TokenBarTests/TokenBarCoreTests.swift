import Foundation
import Testing
@testable import TokenBarCore

@Suite("TokenBarCore Tests")
struct TokenBarCoreTests {
    @Test("CCUsage decoder reconciles extra tokens and missing pricing")
    func ccusageDecoderReconcilesExtraTokensAndMissingPricing() throws {
        let json = """
        {
          "daily": [
            {
              "period": "2026-12-13",
              "agents": [
                {
                  "agent": "antigravity",
                  "inputTokens": 1982748,
                  "outputTokens": 98066,
                  "cacheReadTokens": 16500682,
                  "cacheCreationTokens": 0,
                  "totalTokens": 18621928,
                  "totalCost": 10.4855,
                  "modelBreakdowns": [
                    {
                      "modelName": "gemini-4-neon",
                      "inputTokens": 1907921,
                      "outputTokens": 95025,
                      "cacheReadTokens": 16279651,
                      "cacheCreationTokens": 0,
                      "cost": 10.1625
                    },
                    {
                      "modelName": "gemini-4-hydrogen-tiered-high",
                      "inputTokens": 74827,
                      "outputTokens": 3041,
                      "cacheReadTokens": 221031,
                      "cacheCreationTokens": 0,
                      "cost": 0.3230
                    }
                  ]
                },
                {
                  "agent": "codex",
                  "inputTokens": 488161,
                  "outputTokens": 81453,
                  "cacheReadTokens": 18895104,
                  "cacheCreationTokens": 0,
                  "totalTokens": 19464718,
                  "totalCost": 0,
                  "modelBreakdowns": [
                    {
                      "modelName": "gpt-6.3-astra",
                      "inputTokens": 488161,
                      "outputTokens": 81453,
                      "cacheReadTokens": 18895104,
                      "cacheCreationTokens": 0,
                      "cost": 0,
                      "missingPricing": true
                    }
                  ]
                }
              ]
            }
          ]
        }
        """

        let records = try CCUsagePayloadDecoder.decode(data: Data(json.utf8), updatedAt: 1_700_000_000)
        #expect(records.count == 3)

        let antigravityTotal = records
            .filter { $0.agent == "antigravity" }
            .reduce(Int64(0)) { $0 + $1.totalTokens }
        #expect(antigravityTotal == 18_621_928)

        let astra = try #require(records.first { $0.model == "gpt-6.3-astra" })
        #expect(astra.missingPricing == true)
        #expect(astra.totalTokens == 19_464_718)
    }

    @Test("SQLite repository multi-dimensional filtering, custom pricing, and rolling sync")
    func sqliteRepositoryFilteringAndCustomPricingOverlay() async throws {
        let db = try SQLiteDatabase(path: ":memory:")
        let repo = UsageRepository(database: db)

        let records: [DailyModelUsageRecord] = [
            DailyModelUsageRecord(
                date: "2026-12-12",
                agent: "codex",
                model: "gpt-6.3-astra",
                inputTokens: 1_000_000,
                outputTokens: 500_000,
                cacheReadTokens: 2_000_000,
                cacheCreationTokens: 0,
                totalTokens: 3_500_000,
                costUSD: 0,
                missingPricing: true
            ),
            DailyModelUsageRecord(
                date: "2026-12-13",
                agent: "codex",
                model: "gpt-6.3-astra",
                inputTokens: 500_000,
                outputTokens: 200_000,
                cacheReadTokens: 1_000_000,
                cacheCreationTokens: 0,
                totalTokens: 1_700_000,
                costUSD: 0,
                missingPricing: true
            ),
            DailyModelUsageRecord(
                date: "2026-12-13",
                agent: "dsh",
                model: "workbuddy/deepseek-v4.1-flash",
                inputTokens: 1_000_000,
                outputTokens: 100_000,
                cacheReadTokens: 5_000_000,
                cacheCreationTokens: 0,
                totalTokens: 6_100_000,
                costUSD: 1.5,
                missingPricing: false
            )
        ]

        try await db.replaceUsage(since: nil, records: records)
        let rowCount = try await db.rowCount()
        #expect(rowCount == 3)

        let fixedNow = try #require(DateStringCodec.parse("2026-12-13"))

        // 1. Today filter without pricing overrides
        let todaySnap = try await repo.queryDashboard(
            filter: UsageQueryFilter(preset: .today),
            pricingOverrides: [:],
            now: fixedNow
        )
        #expect(todaySnap.totals.totalTokens == 7_800_000)
        #expect(abs(todaySnap.totals.costUSD - 1.5) < 1e-6)
        #expect(todaySnap.totals.unpricedModels == ["gpt-6.3-astra"])
        #expect(todaySnap.availableAgents == ["dsh", "codex"])

        // 2. Apply custom pricing override for gpt-6.3-astra ($2/M input, $8/M output, $0.2/M cache read)
        let override = ModelPriceOverride(
            modelName: "gpt-6.3-astra",
            inputPerMillionUSD: 2.0,
            outputPerMillionUSD: 8.0,
            cacheReadPerMillionUSD: 0.2
        )
        let pricedSnap = try await repo.queryDashboard(
            filter: UsageQueryFilter(preset: .today, selectedAgents: ["codex"]),
            pricingOverrides: ["gpt-6.3-astra": override],
            now: fixedNow
        )
        // Expected cost: 0.5*2 + 0.2*8 + 1.0*0.2 = 2.8
        #expect(abs(pricedSnap.totals.costUSD - 2.8) < 1e-6)
        #expect(pricedSnap.totals.unpricedModels.isEmpty)
        #expect(pricedSnap.agentSummaries.count == 1)
        #expect(pricedSnap.agentSummaries[0].models[0].usedCustomPricing == true)

        // 3. Model keyword search over 7 days
        let searchSnap = try await repo.queryDashboard(
            filter: UsageQueryFilter(preset: .last7Days, modelSearchText: "deepseek"),
            pricingOverrides: [:],
            now: fixedNow
        )
        #expect(searchSnap.modelSummaries.count == 1)
        #expect(searchSnap.modelSummaries[0].model == "workbuddy/deepseek-v4.1-flash")

        // 4. Rolling window replacement only touches dates >= since
        let updatedDec13 = DailyModelUsageRecord(
            date: "2026-12-13",
            agent: "dsh",
            model: "workbuddy/deepseek-v4.1-flash",
            inputTokens: 2_000_000,
            outputTokens: 200_000,
            cacheReadTokens: 6_000_000,
            cacheCreationTokens: 0,
            totalTokens: 8_200_000,
            costUSD: 2.1,
            missingPricing: false
        )
        try await db.replaceUsage(since: "2026-12-13", records: [updatedDec13])
        let allRows = try await db.fetchUsageRecords(from: "2026-12-01", to: "2026-12-31")
        #expect(allRows.count == 2)
        #expect(allRows.contains { $0.date == "2026-12-12" && $0.agent == "codex" })
        #expect(allRows.contains { $0.date == "2026-12-13" && $0.totalTokens == 8_200_000 })
    }

    @Test("Formatters and date range presets")
    func formattersAndDateRanges() throws {
        #expect(UsageFormatters.formatTokens(540) == "540")
        #expect(UsageFormatters.formatTokens(12_340) == "12.3K")
        #expect(UsageFormatters.formatTokens(225_193_308) == "225.2M")
        #expect(UsageFormatters.formatTokens(1_450_000_000) == "1.45B")
        #expect(UsageFormatters.formatCostUSD(0) == "$0.00")
        #expect(UsageFormatters.formatCostUSD(0.0042) == "$0.0042")
        #expect(UsageFormatters.formatCostUSD(11.906) == "$11.91")

        let now = try #require(DateStringCodec.parse("2026-12-13"))
        let r7 = UsageQueryFilter(preset: .last7Days).resolvedDateRange(now: now)
        #expect(r7.start == "2026-12-07")
        #expect(r7.end == "2026-12-13")

        let r30 = UsageQueryFilter(preset: .last30Days).resolvedDateRange(now: now)
        #expect(r30.start == "2026-11-14")
        #expect(r30.end == "2026-12-13")
    }

    @Test("SyncCoordinator performs initial backfill and skips unchanged subsequent syncs")
    func syncCoordinatorBackfillAndDirtySkip() async throws {
        final class MockCollector: UsageCollector, @unchecked Sendable {
            var callCount = 0
            var lastSince: String?

            func resolveInfo() -> CollectorInfo? {
                CollectorInfo(name: "mock", executablePath: "/bin/mock", isBundled: true, isNativeBinary: true)
            }

            func collectDailyUsage(sinceDate: String?, offline: Bool) async throws -> CollectorBatchResult {
                callCount += 1
                lastSince = sinceDate
                let record = DailyModelUsageRecord(
                    date: DateStringCodec.format(Date()),
                    agent: "codex",
                    model: "gpt-6.3-astra",
                    inputTokens: 1000,
                    outputTokens: 500,
                    cacheReadTokens: 2000,
                    cacheCreationTokens: 0,
                    totalTokens: 3500,
                    costUSD: 0.12,
                    missingPricing: false
                )
                return CollectorBatchResult(records: [record], durationSeconds: 0.01, collectorInfo: resolveInfo()!)
            }
        }

        let db = try SQLiteDatabase(path: ":memory:")
        let mock = MockCollector()
        let detector = DirectoryChangeDetector(watchedRoots: [])
        let coordinator = SyncCoordinator(database: db, detector: detector) { mock }

        // First sync must trigger a full backfill (sinceDate == nil)
        let first = try await coordinator.sync(forceFull: false, ignoreDirtyCheck: false, cooldownSeconds: 60)
        #expect(first.didRunCollector == true)
        #expect(first.wasFullSync == true)
        #expect(mock.callCount == 1)
        #expect(mock.lastSince == nil)

        // Immediate second sync with unchanged fingerprint must skip collector completely
        let second = try await coordinator.sync(forceFull: false, ignoreDirtyCheck: false, cooldownSeconds: 60)
        #expect(second.didRunCollector == false)
        #expect(mock.callCount == 1)

        // Forced delta sync (ignoreDirtyCheck: true) must query rolling window (sinceDate != nil)
        let third = try await coordinator.sync(forceFull: false, ignoreDirtyCheck: true, cooldownSeconds: 60)
        #expect(third.didRunCollector == true)
        #expect(third.wasFullSync == false)
        #expect(mock.callCount == 2)
        #expect(mock.lastSince != nil)
    }

    @Test("PricingCatalog parses OpenRouter/LiteLLM feeds and fills missingPricing models cleanly")
    func pricingCatalogParsingAndThreeTierResolution() async throws {
        let openRouterJSON = """
        {
          "data": [
            {
              "id": "openai/gpt-6.3-astra",
              "pricing": {
                "prompt": "0.000008",
                "completion": "0.00004",
                "input_cache_read": "0.0000004",
                "input_cache_write": "0.00001"
              }
            },
            {
              "id": "openai/gpt-6.3-astra:batch",
              "pricing": {
                "prompt": "0.000004",
                "completion": "0.00002"
              }
            }
          ]
        }
        """

        let parsed = try PricingCatalogUpdater.parseOpenRouterData(Data(openRouterJSON.utf8))
        let catalog = PricingCatalog(updatedAt: Date(), sources: ["OpenRouter"], entries: parsed)

        // Exact bare name & provider/bracket variants should all resolve to standard pricing ($8 / $40 / $0.4 / $10)
        let astra = try #require(catalog.lookup(modelName: "gpt-6.3-astra"))
        #expect(abs(astra.inputPerMillionUSD - 8.0) < 1e-6)
        #expect(abs(astra.outputPerMillionUSD - 40.0) < 1e-6)
        #expect(abs(astra.cacheReadPerMillionUSD - 0.4) < 1e-6)
        #expect(abs(astra.cacheCreationPerMillionUSD - 10.0) < 1e-6)
        #expect(catalog.lookup(modelName: "[pi] gpt-6.3-astra") != nil)

        // Verify three-tier resolution in UsageRepository: catalog fills missingPricing, custom override beats catalog
        let db = try SQLiteDatabase(path: ":memory:")
        let repo = UsageRepository(database: db)
        let row = DailyModelUsageRecord(
            date: "2026-12-13",
            agent: "codex",
            model: "gpt-6.3-astra",
            inputTokens: 1_000_000,
            outputTokens: 100_000,
            cacheReadTokens: 10_000_000,
            cacheCreationTokens: 0,
            totalTokens: 11_100_000,
            costUSD: 0,
            missingPricing: true
        )
        try await db.replaceUsage(since: nil, records: [row])

        let now = try #require(DateStringCodec.parse("2026-12-13"))
        let catalogSnap = try await repo.queryDashboard(
            filter: UsageQueryFilter(preset: .today),
            pricingOverrides: [:],
            pricingCatalog: catalog,
            now: now
        )
        // Expected: 1*8 + 0.1*40 + 10*0.4 = 8 + 4 + 4 = 16.0
        #expect(abs(catalogSnap.totals.costUSD - 16.0) < 1e-6)
        #expect(catalogSnap.totals.unpricedModels.isEmpty)
        #expect(catalogSnap.modelSummaries[0].usedCatalogPricing == true)
        #expect(catalogSnap.modelSummaries[0].usedCustomPricing == false)

        // Verify SQLite-backed pricing_catalog lookup works with zero in-memory catalog (pricingCatalog: nil)
        try await db.replacePricingCatalog(catalog)
        let dbMeta = try #require(try await db.pricingCatalogMetadata())
        #expect(dbMeta.modelCount == parsed.count)
        let dbCatalogSnap = try await repo.queryDashboard(
            filter: UsageQueryFilter(preset: .today),
            pricingOverrides: [:],
            pricingCatalog: nil,
            now: now
        )
        #expect(abs(dbCatalogSnap.totals.costUSD - 16.0) < 1e-6)
        #expect(dbCatalogSnap.modelSummaries[0].usedCatalogPricing == true)
    }
}
