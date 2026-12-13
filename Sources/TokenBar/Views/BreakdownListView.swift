import AppKit
import SwiftUI
import TokenBarCore

struct BreakdownListView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            // Section header: By Agent vs By Model + Sort Key (using crisp AccentSegmentedControl)
            HStack(spacing: 8) {
                AccentSegmentedControl(
                    options: BreakdownMode.allCases,
                    selection: $viewModel.breakdownMode,
                    titleProvider: \.title,
                    fontSize: 11,
                    verticalPadding: 4.5
                )
                .frame(width: 158)

                Spacer()

                HStack(spacing: 5) {
                    Text("排序")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    AccentSegmentedControl(
                        options: UsageSortKey.allCases,
                        selection: Binding(
                            get: { viewModel.filter.sortKey },
                            set: { key in
                                viewModel.applyFilterChange { $0.sortKey = key }
                            }
                        ),
                        titleProvider: \.title,
                        fontSize: 10.5,
                        verticalPadding: 4.5
                    )
                    .frame(width: 106)
                }
            }

            if viewModel.snapshot.totals.totalTokens == 0 {
                emptyStateCard
            } else if viewModel.breakdownMode == .byAgent {
                VStack(spacing: 8) {
                    ForEach(viewModel.snapshot.agentSummaries) { agent in
                        agentCard(agent)
                    }
                }
            } else {
                VStack(spacing: 6) {
                    ForEach(viewModel.snapshot.modelSummaries) { model in
                        modelRankCard(model)
                    }
                }
            }
        }
    }

    private var emptyStateCard: some View {
        VStack(spacing: 6) {
            Image(systemName: viewModel.isSyncing ? "arrow.triangle.2.circlepath" : "tray")
                .font(.system(size: 20))
                .foregroundStyle(.tertiary)
            Text(viewModel.isSyncing ? "正在首次加载本地用量数据…" : "当前筛选条件下暂无用量记录")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            if !viewModel.isSyncing && viewModel.filter.preset == .today {
                Button("查看近 7 天数据") {
                    viewModel.applyFilterChange { $0.preset = .last7Days }
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5, weight: .medium))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .tokenBarCard(cornerRadius: 11)
    }

    private func agentCard(_ agent: AgentUsageSummary) -> some View {
        let isExpanded = !viewModel.collapsedAgents.contains(agent.agent)
        let totalShare = viewModel.snapshot.totals.totalTokens > 0
            ? Double(agent.totalTokens) / Double(viewModel.snapshot.totals.totalTokens)
            : 0
        let agentColor = AgentColorPalette.color(for: agent.agent)

        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    if isExpanded {
                        viewModel.collapsedAgents.insert(agent.agent)
                    } else {
                        viewModel.collapsedAgents.remove(agent.agent)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(agentColor)
                        .frame(width: 3.5, height: 18)

                    Text(agent.agent)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text("\(agent.models.count) 模型 · \(UsageFormatters.formatPercent(totalShare))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)

                    Spacer()

                    VStack(alignment: .trailing, spacing: 1) {
                        Text(UsageFormatters.formatTokens(agent.totalTokens))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary)
                        HStack(spacing: 3) {
                            if agent.hasMissingPricing {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(TokenBarTheme.amber)
                            }
                            Text(UsageFormatters.formatCostUSD(agent.costUSD))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 12)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded && !agent.models.isEmpty {
                Divider()
                    .opacity(0.6)
                    .padding(.horizontal, 11)
                VStack(spacing: 0) {
                    ForEach(Array(agent.models.enumerated()), id: \.element.id) { idx, model in
                        modelDetailRow(model, showAgents: false)
                        if idx < agent.models.count - 1 {
                            Divider()
                                .opacity(0.4)
                                .padding(.leading, 22)
                                .padding(.trailing, 11)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .tokenBarCard(cornerRadius: 11)
    }

    private func modelRankCard(_ model: ModelUsageSummary) -> some View {
        modelDetailRow(model, showAgents: true)
            .padding(.vertical, 3)
            .tokenBarCard(cornerRadius: 10)
    }

    private func modelDetailRow(_ model: ModelUsageSummary, showAgents: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(model.model)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .contextMenu {
                        Button("复制模型 ID") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(model.model, forType: .string)
                        }
                        Button("设置自定义单价…") {
                            viewModel.screen = .settings(prefillPricingModel: model.model)
                        }
                    }

                if model.usedCustomPricing {
                    Text("自定义价")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(TokenBarTheme.accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(TokenBarTheme.accent.opacity(0.12), in: Capsule())
                } else if model.usedCatalogPricing {
                    Text("价格库")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(TokenBarTheme.emerald)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(TokenBarTheme.emerald.opacity(0.13), in: Capsule())
                } else if model.missingPricing {
                    Button {
                        viewModel.screen = .settings(prefillPricingModel: model.model)
                    } label: {
                        Text("设单价")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(TokenBarTheme.amber)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(TokenBarTheme.amber.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("该模型暂无内置价格，点击添加自定义单价")
                }

                Spacer()

                Text(UsageFormatters.formatTokens(model.totalTokens))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)

                Text(UsageFormatters.formatCostUSD(model.costUSD))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 50, alignment: .trailing)
            }

            HStack(spacing: 8) {
                if showAgents {
                    HStack(spacing: 4) {
                        ForEach(model.agents, id: \.self) { a in
                            Text(a)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(AgentColorPalette.color(for: a))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(AgentColorPalette.color(for: a).opacity(0.12), in: Capsule())
                        }
                    }
                }

                Text("In \(UsageFormatters.formatTokens(model.inputTokens))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text("Out \(UsageFormatters.formatTokens(model.outputTokens))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                if model.cacheReadTokens > 0 {
                    Text("Cache \(UsageFormatters.formatTokens(model.cacheReadTokens))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                if model.cacheCreationTokens > 0 {
                    Text("W \(UsageFormatters.formatTokens(model.cacheCreationTokens))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
    }
}
