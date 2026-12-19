import Charts
import SwiftUI
import TokenBarCore

struct UsageChartView: View {
    @Bindable var viewModel: AppViewModel

    private var points: [DailyChartPoint] {
        viewModel.snapshot.dailyChartPoints
    }

    private var distinctDates: [String] {
        Array(Set(points.map(\.date))).sorted()
    }

    /// Evenly spaced full ISO dates ("YYYY-MM-DD") for X-axis ticks so 30-day or multi-month charts never overlap.
    private var xAxisTickDates: [String] {
        let dates = distinctDates
        guard !dates.isEmpty else { return [] }
        let maxTicks = 6
        if dates.count <= maxTicks {
            return dates
        }
        var indices: [Int] = []
        let lastIndex = dates.count - 1
        let segments = maxTicks - 1
        for i in 0...segments {
            let idx = Int((Double(i) * Double(lastIndex) / Double(segments)).rounded())
            if indices.last != idx {
                indices.append(idx)
            }
        }
        return indices.map { dates[$0] }
    }

    private var isMultiDayRange: Bool {
        let range = viewModel.filter.resolvedDateRange()
        return range.start != range.end || distinctDates.count > 1
    }

    var body: some View {
        if viewModel.snapshot.totals.totalTokens == 0 {
            EmptyView()
        } else if isMultiDayRange && !points.isEmpty {
            multiDayTrendCard
        } else if !viewModel.snapshot.agentSummaries.isEmpty {
            singleDayShareCard
        }
    }

    private var singleDayShareCard: some View {
        let agents = viewModel.snapshot.agentSummaries
        let totalMetric: Double = viewModel.filter.sortKey == .cost
            ? max(1e-9, viewModel.snapshot.totals.costUSD)
            : max(1.0, Double(viewModel.snapshot.totals.totalTokens))

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Agent 占比分布")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(viewModel.filter.sortKey == .cost ? "按费用" : "按 Token")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(TokenBarTheme.controlTrack, in: Capsule())
            }

            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(agents) { item in
                        let val = viewModel.filter.sortKey == .cost ? item.costUSD : Double(item.totalTokens)
                        let ratio = val / totalMetric
                        if ratio > 0 {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(AgentColorPalette.color(for: item.agent))
                                .frame(width: max(3, geo.size.width * ratio))
                                .help("\(item.agent): \(UsageFormatters.formatTokens(item.totalTokens)) (\(UsageFormatters.formatPercent(ratio)))")
                        }
                    }
                }
            }
            .frame(height: 10)

            HStack(spacing: 10) {
                ForEach(agents.prefix(5)) { item in
                    let val = viewModel.filter.sortKey == .cost ? item.costUSD : Double(item.totalTokens)
                    let ratio = val / totalMetric
                    HStack(spacing: 4) {
                        Circle()
                            .fill(AgentColorPalette.color(for: item.agent))
                            .frame(width: 6, height: 6)
                        Text(item.agent)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.primary)
                        Text(UsageFormatters.formatPercent(ratio))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
        }
        .padding(11)
        .tokenBarCard(cornerRadius: 11)
    }

    private var multiDayTrendCard: some View {
        let sortByCost = viewModel.filter.sortKey == .cost
        let agentNames = Array(Set(points.map(\.agent))).sorted()

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("每日趋势")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let selectedDate = viewModel.selectedChartDate,
                   let daySummary = summaryForDate(selectedDate) {
                    Button {
                        // Defer structural transition to next main-actor turn so button mouse-up completes cleanly
                        // before this button and multiDayTrendCard are torn down.
                        let targetDate = selectedDate
                        Task { @MainActor in
                            viewModel.selectSingleDay(targetDate)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("\(DateStringCodec.shortLabel(selectedDate)): \(sortByCost ? UsageFormatters.formatCostUSD(daySummary.cost) : UsageFormatters.formatTokens(daySummary.tokens))")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            Text("查看当日 →")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(TokenBarTheme.accent)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(sortByCost ? "按费用 (USD)" : "按 Token")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(TokenBarTheme.controlTrack, in: Capsule())
                }
            }

            Chart(points) { pt in
                let isDimmed = viewModel.selectedChartDate != nil && viewModel.selectedChartDate != pt.date
                BarMark(
                    x: .value("日期", pt.date),
                    y: .value(sortByCost ? "费用" : "Token", sortByCost ? pt.costUSD : Double(pt.totalTokens))
                )
                .foregroundStyle(by: .value("Agent", pt.agent))
                .opacity(isDimmed ? 0.30 : 1.0)
                .cornerRadius(2.5)
            }
            .chartForegroundStyleScale(
                domain: agentNames,
                range: agentNames.map { AgentColorPalette.color(for: $0) }
            )
            .chartLegend(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                        .foregroundStyle(Color.primary.opacity(0.1))
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(sortByCost ? UsageFormatters.formatCostUSD(v) : UsageFormatters.formatTokens(Int64(v)))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: xAxisTickDates) { value in
                    AxisValueLabel {
                        if let fullDate = value.as(String.self) {
                            Text(DateStringCodec.shortLabel(fullDate))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let plotAnchor = proxy.plotFrame else { return }
                            let plotFrame = geo[plotAnchor]
                            let xInPlot = location.x - plotFrame.origin.x
                            guard xInPlot >= 0, xInPlot <= plotFrame.width else {
                                viewModel.selectedChartDate = nil
                                return
                            }
                            if let tappedDate = resolveTappedDate(atPlotX: xInPlot, proxy: proxy) {
                                viewModel.selectedChartDate = (viewModel.selectedChartDate == tappedDate) ? nil : tappedDate
                            }
                        }
                }
            }
            .frame(height: 118)
            .clipped()
        }
        .padding(11)
        .tokenBarCard(cornerRadius: 11)
    }

    /// Resolves the exact bar date under `xInPlot` (already converted into plotFrame coordinates).
    /// Matches against the rendered bar centers via `proxy.position(forX:)` for sub-pixel accuracy,
    /// falling back to `proxy.value(atX:)`.
    private func resolveTappedDate(atPlotX xInPlot: CGFloat, proxy: ChartProxy) -> String? {
        var bestDate: String?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for date in distinctDates {
            if let centerX = proxy.position(forX: date) {
                let dist = abs(centerX - xInPlot)
                if dist < bestDistance {
                    bestDistance = dist
                    bestDate = date
                }
            }
        }
        if let bestDate {
            return bestDate
        }
        return proxy.value(atX: xInPlot, as: String.self)
    }

    private func summaryForDate(_ date: String) -> (tokens: Int64, cost: Double)? {
        let dayPoints = points.filter { $0.date == date }
        guard !dayPoints.isEmpty else { return nil }
        return (
            dayPoints.reduce(0) { $0 + $1.totalTokens },
            dayPoints.reduce(0) { $0 + $1.costUSD }
        )
    }
}
