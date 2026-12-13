import SwiftUI
import TokenBarCore

struct SummaryHeaderView: View {
    @Bindable var viewModel: AppViewModel

    private var totals: UsageTotals {
        viewModel.snapshot.totals
    }

    var body: some View {
        VStack(spacing: 10) {
            // Primary KPI row
            HStack(spacing: 10) {
                kpiCard(
                    title: "Total Tokens",
                    icon: "bolt.horizontal.fill",
                    value: UsageFormatters.formatTokens(totals.totalTokens),
                    subtitle: "\(UsageFormatters.formatTokensExact(totals.totalTokens)) · \(viewModel.snapshot.activeDaysCount) 天",
                    accent: TokenBarTheme.dataBlue
                )

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Image(systemName: "dollarsign.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(TokenBarTheme.emerald)
                        Text("估算费用")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !totals.unpricedModels.isEmpty {
                            Button {
                                viewModel.screen = .settings(prefillPricingModel: totals.unpricedModels.first)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "exclamationmark.circle.fill")
                                        .font(.system(size: 9.5))
                                    Text("\(totals.unpricedModels.count) 未定价")
                                        .font(.system(size: 9.5, weight: .semibold))
                                }
                                .foregroundStyle(TokenBarTheme.amber)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(TokenBarTheme.amber.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("点击为未定价模型配置自定义单价：\(totals.unpricedModels.joined(separator: ", "))")
                        }
                    }

                    Text(UsageFormatters.formatCostUSD(totals.costUSD))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)

                    Text("缓存命中率 \(UsageFormatters.formatPercent(totals.cacheHitRate))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tokenBarCard(cornerRadius: 11)
            }

            // Token composition stacked bar + legend
            if totals.totalTokens > 0 {
                VStack(spacing: 6) {
                    GeometryReader { geo in
                        let total = max(1.0, Double(totals.totalTokens))
                        let segments: [(Double, Color)] = [
                            (Double(totals.inputTokens) / total, TokenBarTheme.dataBlue),
                            (Double(totals.outputTokens) / total, TokenBarTheme.plum),
                            (Double(totals.cacheReadTokens) / total, TokenBarTheme.sage),
                            (Double(totals.cacheCreationTokens) / total, TokenBarTheme.ochre),
                            (Double(totals.otherTokens) / total, TokenBarTheme.stone)
                        ].filter { $0.0 > 0 }

                        HStack(spacing: 1.5) {
                            ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(seg.1)
                                    .frame(width: max(2, geo.size.width * seg.0))
                            }
                        }
                    }
                    .frame(height: 6.5)

                    HStack(spacing: 10) {
                        legendItem(label: "In", value: totals.inputTokens, color: TokenBarTheme.dataBlue)
                        legendItem(label: "Out", value: totals.outputTokens, color: TokenBarTheme.plum)
                        legendItem(label: "Cache", value: totals.cacheReadTokens, color: TokenBarTheme.sage)
                        if totals.cacheCreationTokens > 0 {
                            legendItem(label: "Write", value: totals.cacheCreationTokens, color: TokenBarTheme.ochre)
                        }
                        if totals.otherTokens > 0 {
                            legendItem(label: "Other", value: totals.otherTokens, color: TokenBarTheme.stone)
                        }
                        Spacer()
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8.5)
                .tokenBarCard(cornerRadius: 10)
            }
        }
    }

    private func kpiCard(title: String, icon: String, value: String, subtitle: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)

            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tokenBarCard(cornerRadius: 11)
    }

    private func legendItem(label: String, value: Int64, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(UsageFormatters.formatTokens(value))
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
        }
    }
}
