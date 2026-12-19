import AppKit
import SwiftUI
import TokenBarCore

struct SettingsView: View {
    @Bindable var viewModel: AppViewModel
    let prefillModelName: String?

    var body: some View {
        VStack(spacing: 0) {
            // Crisp top bar matching Dashboard
            HStack(spacing: 8) {
                Button {
                    viewModel.screen = .dashboard
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("返回")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(TokenBarTheme.controlTrack, in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Text("偏好设置")
                    .font(.system(size: 13.5, weight: .bold))

                Spacer()
                Color.clear.frame(width: 58, height: 1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(TokenBarTheme.chromeBackground)

            Divider().opacity(0.6)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    generalSection
                    pricingSection
                    engineAndDataSection
                    aboutSection
                }
                .padding(14)
            }
            .scrollIndicators(.hidden)
        }
        .background(TokenBarTheme.canvasBackground)
        .onAppear {
            viewModel.customPathInput = viewModel.preferences.customCCUsagePath
            if let prefillModelName, !prefillModelName.isEmpty {
                loadModelIntoForm(prefillModelName)
            }
        }
    }

    private var generalSection: some View {
        settingsCard(title: "常规与状态栏", icon: "slider.horizontal.3", iconColor: TokenBarTheme.accent) {
            VStack(alignment: .leading, spacing: 11) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("状态栏显示")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Menu {
                            ForEach(StatusBarDisplayMode.allCases) { mode in
                                Button {
                                    viewModel.updatePreferences { $0.statusBarDisplayMode = mode }
                                } label: {
                                    if viewModel.preferences.statusBarDisplayMode == mode {
                                        Label(mode.title, systemImage: "checkmark")
                                    } else {
                                        Text(mode.title)
                                    }
                                }
                            }
                        } label: {
                            Text(viewModel.preferences.statusBarDisplayMode.title)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.primary)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(TokenBarTheme.controlTrack, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }

                    // Live inline status bar preview (actual menu bar updates cleanly on close without jumping)
                    HStack(spacing: 6) {
                        Text("预览")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 3) {
                            Image(systemName: "gauge.with.dots.needle.67percent")
                                .font(.system(size: 10.5, weight: .medium))
                            let previewTitle = viewModel.statusBarTitleText().trimmingCharacters(in: .whitespaces)
                            if !previewTitle.isEmpty {
                                Text(previewTitle)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            }
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(TokenBarTheme.controlTrack.opacity(0.85), in: RoundedRectangle(cornerRadius: 5, style: .continuous))

                        Spacer()
                        Text("关闭弹窗后自动应用到状态栏")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                }

                Divider().opacity(0.5)

                Toggle(
                    isOn: Binding(
                        get: { viewModel.preferences.autoSyncEnabled },
                        set: { enabled in
                            viewModel.updatePreferences { $0.autoSyncEnabled = enabled }
                        }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("目录变更时后台静默更新")
                            .font(.system(size: 12, weight: .medium))
                        Text("仅检测到 Agent 日志变化时触发，空闲时 0% CPU")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                if viewModel.preferences.autoSyncEnabled {
                    HStack {
                        Text("最小同步冷却间隔")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker(
                            "",
                            selection: Binding(
                                get: { viewModel.preferences.autoSyncCooldownSeconds },
                                set: { secs in
                                    viewModel.updatePreferences { $0.autoSyncCooldownSeconds = secs }
                                }
                            )
                        ) {
                            Text("30 秒").tag(30)
                            Text("1 分钟").tag(60)
                            Text("3 分钟").tag(180)
                            Text("5 分钟").tag(300)
                        }
                        .labelsHidden()
                        .frame(width: 110)
                    }
                }

                Divider().opacity(0.5)

                Toggle(
                    isOn: Binding(
                        get: { viewModel.launchAtLoginEnabled },
                        set: { viewModel.setLaunchAtLogin($0) }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("登录 macOS 时自动启动")
                            .font(.system(size: 12, weight: .medium))
                        if !viewModel.launchAtLoginAvailable {
                            Text("需通过打包后的 TokenBar.app 启动才可开启")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!viewModel.launchAtLoginAvailable)
            }
        }
    }

    private var pricingSection: some View {
        settingsCard(title: "模型价格库与自定义单价 (USD / 1M Tokens)", icon: "tag.fill", iconColor: TokenBarTheme.emerald) {
            VStack(alignment: .leading, spacing: 10) {
                // Independent online pricing catalog bar
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("在线开源价格库")
                            .font(.system(size: 11.5, weight: .semibold))
                        if let status = viewModel.pricingCatalogStatusText {
                            Text(status)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        } else if let catalogMeta = viewModel.pricingCatalogMeta {
                            Text("已缓存 \(catalogMeta.modelCount) 条 · \(UsageFormatters.formatRelativeSync(catalogMeta.updatedAt))")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        } else {
                            Text("不依赖 ccusage 版本，一键拉取最新模型官方单价")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Button {
                        Task {
                            await viewModel.updateOnlinePricingCatalog()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if viewModel.isUpdatingPricingCatalog {
                                ProgressView()
                                    .controlSize(.small)
                                    .scaleEffect(0.65)
                                    .frame(width: 12, height: 12)
                            } else {
                                Image(systemName: "arrow.down.circle")
                                    .font(.system(size: 10.5))
                            }
                            Text(viewModel.isUpdatingPricingCatalog ? "更新中…" : "更新价格库")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(TokenBarTheme.primaryForeground)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(TokenBarTheme.primaryFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isUpdatingPricingCatalog)
                }
                .padding(8.5)
                .background(TokenBarTheme.controlTrack.opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Divider().opacity(0.5)

                let missingWithoutOverride = viewModel.unpricedModels.filter { viewModel.pricingOverrides[$0] == nil }
                if !missingWithoutOverride.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("检测到未定价模型，点击一键填入：")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(TokenBarTheme.amber)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(missingWithoutOverride, id: \.self) { m in
                                    Button {
                                        loadModelIntoForm(m)
                                    } label: {
                                        Text("+ \(m)")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3.5)
                                            .background(TokenBarTheme.amber.opacity(0.15), in: Capsule())
                                            .foregroundStyle(TokenBarTheme.amber)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                VStack(spacing: 8) {
                    TextField("模型名称（如 gpt-6.3-astra）", text: $viewModel.pricingModelNameInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                        .autocorrectionDisabled(true)

                    HStack(spacing: 6) {
                        priceField("Input", text: $viewModel.pricingInputText)
                        priceField("Output", text: $viewModel.pricingOutputText)
                        priceField("Cache Read", text: $viewModel.pricingCacheReadText)
                        priceField("Cache Write", text: $viewModel.pricingCacheWriteText)
                    }

                    HStack {
                        Spacer()
                        Button {
                            saveCurrentPriceForm()
                        } label: {
                            Text("保存单价")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(TokenBarTheme.primaryForeground)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(
                                    viewModel.pricingModelNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        ? AnyShapeStyle(Color.gray.opacity(0.35))
                                        : AnyShapeStyle(TokenBarTheme.primaryFill),
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(viewModel.pricingModelNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                let overrides = viewModel.pricingOverrides.values.sorted { $0.modelName < $1.modelName }
                if !overrides.isEmpty {
                    Divider().opacity(0.5)
                    VStack(spacing: 7) {
                        ForEach(overrides) { item in
                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.modelName)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .lineLimit(1)
                                    Text(
                                        String(
                                            format: "In $%.3g · Out $%.3g · CacheR $%.3g · CacheW $%.3g",
                                            item.inputPerMillionUSD,
                                            item.outputPerMillionUSD,
                                            item.cacheReadPerMillionUSD,
                                            item.cacheCreationPerMillionUSD
                                        )
                                    )
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    loadModelIntoForm(item.modelName)
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.system(size: 11))
                                        .foregroundStyle(TokenBarTheme.accent)
                                }
                                .buttonStyle(.borderless)

                                Button {
                                    viewModel.removePriceOverride(modelName: item.modelName)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
        }
    }

    private var engineAndDataSection: some View {
        settingsCard(title: "采集引擎与本地数据", icon: "cpu.fill", iconColor: TokenBarTheme.accentSecondary) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("采集引擎来源")
                        .font(.system(size: 12, weight: .medium))
                    AccentSegmentedControl(
                        options: CollectorSourcePreference.allCases,
                        selection: Binding(
                            get: { viewModel.preferences.collectorSource },
                            set: { src in
                                viewModel.updatePreferences { $0.collectorSource = src }
                            }
                        ),
                        titleProvider: { src in
                            switch src {
                            case .auto: return "自动优先"
                            case .bundledOnly: return "内置引擎"
                            case .systemOnly: return "系统 ccusage"
                            }
                        },
                        fontSize: 11,
                        verticalPadding: 5
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("自定义 ccusage 路径（留空自动探测）")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        TextField("/path/to/ccusage", text: $viewModel.customPathInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                            .autocorrectionDisabled(true)
                        Button("应用") {
                            viewModel.updatePreferences { $0.customCCUsagePath = viewModel.customPathInput }
                        }
                        .controlSize(.small)
                    }
                }

                if let info = viewModel.collectorInfo {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(TokenBarTheme.emerald)
                                .frame(width: 6, height: 6)
                            Text("当前引擎：\(info.name)")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        Text(info.executablePath)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(TokenBarTheme.controlTrack.opacity(0.65), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                HStack {
                    let dbKB = Double(viewModel.databaseSizeBytes) / 1024.0
                    Text(String(format: "SQLite 索引：%lld 行 · %.1f KB", viewModel.totalStoredRows, dbKB))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                HStack(spacing: 8) {
                    Button {
                        Task {
                            await viewModel.syncIfNeeded(forceFull: true, ignoreDirtyCheck: true)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10.5))
                            Text("全量重同步历史")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(TokenBarTheme.primaryForeground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(TokenBarTheme.primaryFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isSyncing)

                    Button {
                        viewModel.revealDataDirectoryInFinder()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "folder")
                                .font(.system(size: 10.5))
                            Text("打开数据目录")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(TokenBarTheme.controlTrack, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var aboutSection: some View {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"

        return settingsCard(title: "关于 TokenBar", icon: "info.circle.fill", iconColor: .secondary) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(TokenBarTheme.primaryFill)
                            .frame(width: 34, height: 34)
                        Image(systemName: "gauge.with.dots.needle.67percent")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(TokenBarTheme.primaryForeground)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("TokenBar")
                                .font(.system(size: 13, weight: .bold))
                            Text("v\(appVersion) (\(buildNumber))")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(TokenBarTheme.controlTrack, in: Capsule())
                        }
                        Text("轻量、原生、非入侵的 macOS 多 Agent Token 统计工具")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                Divider().opacity(0.5)

                VStack(alignment: .leading, spacing: 4) {
                    aboutMetaRow(label: "开源协议", value: "MIT License")
                    aboutMetaRow(label: "隐私策略", value: "纯本地只读 · 默认离线 · 零遥测")
                    aboutMetaRow(label: "采集致谢", value: "兼容并致谢 ccusage (MIT)")
                }

                HStack(spacing: 8) {
                    Button {
                        copyDiagnostics(version: appVersion, build: buildNumber)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: viewModel.didCopyDiagnostics ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10))
                            Text(viewModel.didCopyDiagnostics ? "已复制诊断信息" : "复制诊断信息")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(viewModel.didCopyDiagnostics ? TokenBarTheme.emerald : .primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(TokenBarTheme.controlTrack, in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    if let licenseURL = Bundle.main.url(forResource: "THIRD_PARTY_LICENSES", withExtension: "md") {
                        Button {
                            NSWorkspace.shared.open(licenseURL)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "text.document")
                                    .font(.system(size: 10))
                                Text("第三方许可")
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(TokenBarTheme.controlTrack, in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func aboutMetaRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.primary)
        }
    }

    private func copyDiagnostics(version: String, build: String) {
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let engine = viewModel.collectorInfo?.name ?? "未检测到"
        let dbKB = String(format: "%.1f KB", Double(viewModel.databaseSizeBytes) / 1024.0)
        let text = """
        TokenBar: v\(version) (\(build))
        macOS: \(osVersion)
        Engine: \(engine)
        Database: \(viewModel.totalStoredRows) rows (\(dbKB))
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        viewModel.didCopyDiagnostics = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            viewModel.didCopyDiagnostics = false
        }
    }

    private func settingsCard<Content: View>(
        title: String,
        icon: String,
        iconColor: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(iconColor)
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.85))
            }
            content()
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tokenBarCard(cornerRadius: 11)
        }
    }

    private func priceField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("0", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
                .autocorrectionDisabled(true)
        }
    }

    private func loadModelIntoForm(_ name: String) {
        viewModel.pricingModelNameInput = name
        if let existing = viewModel.pricingOverrides[name] {
            viewModel.pricingInputText = formatEditableNumber(existing.inputPerMillionUSD)
            viewModel.pricingOutputText = formatEditableNumber(existing.outputPerMillionUSD)
            viewModel.pricingCacheReadText = formatEditableNumber(existing.cacheReadPerMillionUSD)
            viewModel.pricingCacheWriteText = formatEditableNumber(existing.cacheCreationPerMillionUSD)
        } else {
            viewModel.pricingInputText = ""
            viewModel.pricingOutputText = ""
            viewModel.pricingCacheReadText = ""
            viewModel.pricingCacheWriteText = ""
        }
    }

    private func saveCurrentPriceForm() {
        let name = viewModel.pricingModelNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let override = ModelPriceOverride(
            modelName: name,
            inputPerMillionUSD: Double(viewModel.pricingInputText) ?? 0,
            outputPerMillionUSD: Double(viewModel.pricingOutputText) ?? 0,
            cacheReadPerMillionUSD: Double(viewModel.pricingCacheReadText) ?? 0,
            cacheCreationPerMillionUSD: Double(viewModel.pricingCacheWriteText) ?? 0
        )
        viewModel.savePriceOverride(override)
        viewModel.pricingModelNameInput = ""
        viewModel.pricingInputText = ""
        viewModel.pricingOutputText = ""
        viewModel.pricingCacheReadText = ""
        viewModel.pricingCacheWriteText = ""
    }

    private func formatEditableNumber(_ val: Double) -> String {
        val == 0 ? "" : String(format: "%g", val)
    }
}
