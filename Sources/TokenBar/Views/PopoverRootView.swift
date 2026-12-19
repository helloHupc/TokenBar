import AppKit
import SwiftUI
import TokenBarCore

struct PopoverRootView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            switch viewModel.screen {
            case .dashboard:
                dashboardHeader
                Divider().opacity(0.6)
                datePresetBar
                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            // Top spacer doubles as the exact y=0 scroll anchor so scrolling to top never clips padding.
                            Color.clear
                                .frame(height: 8)
                                .id("dashboard-top")

                            VStack(spacing: 12) {
                                if let err = viewModel.lastErrorMessage {
                                    errorBanner(err)
                                }
                                FilterBarView(viewModel: viewModel)
                                SummaryHeaderView(viewModel: viewModel)
                                UsageChartView(viewModel: viewModel)
                                BreakdownListView(viewModel: viewModel)
                            }
                            .padding(.horizontal, 14)
                            .padding(.bottom, 12)
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: viewModel.filter.preset) { _, _ in
                        scrollProxy.scrollTo("dashboard-top", anchor: .top)
                    }
                    .onChange(of: viewModel.expandedCustomDateEditor) { _, newValue in
                        if newValue != nil {
                            scrollProxy.scrollTo("dashboard-top", anchor: .top)
                        }
                    }
                }
                Divider().opacity(0.6)
                footerBar

            case .settings(let prefillModel):
                SettingsView(viewModel: viewModel, prefillModelName: prefillModel)
            }
        }
        .frame(width: 448, height: 590)
        .background(TokenBarTheme.canvasBackground)
        .tint(TokenBarTheme.accent)
    }

    private var dashboardHeader: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(TokenBarTheme.primaryFill)
                    .frame(width: 22, height: 22)
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(TokenBarTheme.primaryForeground)
            }

            Text("TokenBar")
                .font(.system(size: 14, weight: .bold))

            Text(dateRangeBadgeText)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(TokenBarTheme.controlTrack, in: Capsule())

            Spacer()

            Button {
                Task {
                    await viewModel.syncIfNeeded(forceFull: false, ignoreDirtyCheck: true)
                }
            } label: {
                if viewModel.isSyncing {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.75)
                        .frame(width: 16, height: 16)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.borderless)
            .help("立即同步最新数据")
            .disabled(viewModel.isSyncing)

            Button {
                viewModel.screen = .settings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("偏好设置与自定义单价")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(TokenBarTheme.chromeBackground)
    }

    private var datePresetBar: some View {
        AccentSegmentedControl(
            options: DateRangePreset.allCases,
            selection: Binding(
                get: { viewModel.filter.preset },
                set: { newPreset in
                    if newPreset != .custom {
                        viewModel.expandedCustomDateEditor = nil
                    }
                    viewModel.applyFilterChange { $0.preset = newPreset }
                }
            ),
            titleProvider: \.title,
            fontSize: 11.5,
            verticalPadding: 5.5
        )
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private var dateRangeBadgeText: String {
        let range = viewModel.filter.resolvedDateRange()
        if range.start == range.end {
            return range.start
        }
        return "\(DateStringCodec.shortLabel(range.start))–\(DateStringCodec.shortLabel(range.end))"
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(TokenBarTheme.amber)
                .font(.system(size: 12))
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button {
                viewModel.lastErrorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(9)
        .background(TokenBarTheme.amber.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(TokenBarTheme.amber.opacity(0.35), lineWidth: 0.75)
        )
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(viewModel.isSyncing ? TokenBarTheme.amber : TokenBarTheme.emerald)
                .frame(width: 6.5, height: 6.5)

            Text(syncFooterText)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()

            Button {
                viewModel.exportCurrentViewAsCSV()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 10))
                    Text("导出")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(TokenBarTheme.controlTrack, in: Capsule())
            }
            .buttonStyle(.plain)
            .help("将当前筛选范围内的用量明细导出为 CSV 表格")

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("退出 TokenBar")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8.5)
        .background(TokenBarTheme.chromeBackground)
    }

    private var syncFooterText: String {
        if viewModel.isSyncing {
            return "正在同步本地用量…"
        }
        var text = UsageFormatters.formatRelativeSync(viewModel.lastSyncDate)
        if let dur = viewModel.lastSyncDurationSeconds, dur > 0 {
            text += String(format: " · %.2fs", dur)
        }
        return text
    }
}
