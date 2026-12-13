import SwiftUI
import TokenBarCore

struct FilterBarView: View {
    @Bindable var viewModel: AppViewModel

    private var hasActiveEntityFilter: Bool {
        !viewModel.filter.selectedAgents.isEmpty
            || viewModel.filter.selectedModel != nil
            || !viewModel.filter.modelSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            // 1. Segmented date range tabs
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

            // 2. Refined custom date range pills + inline graphical calendar
            if viewModel.filter.preset == .custom {
                customDateRangeSection
            }

            // 3. Agent multi-select pills (clean centered text only, no leading dot)
            if !viewModel.snapshot.availableAgents.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        agentPill(
                            title: "全部 Agent",
                            isSelected: viewModel.filter.selectedAgents.isEmpty
                        ) {
                            viewModel.applyFilterChange { $0.selectedAgents.removeAll() }
                        }

                        ForEach(viewModel.snapshot.availableAgents, id: \.self) { agent in
                            let isSelected = viewModel.filter.selectedAgents.contains(agent)
                            agentPill(
                                title: agent,
                                isSelected: isSelected
                            ) {
                                viewModel.applyFilterChange { filter in
                                    if filter.selectedAgents.contains(agent) {
                                        filter.selectedAgents.remove(agent)
                                    } else {
                                        filter.selectedAgents.insert(agent)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 1)
                }
                .scrollIndicators(.hidden)
            }

            // 4. Model search box + clean exact model dropdown selector
            HStack(spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField(
                        "搜索模型关键词…",
                        text: Binding(
                            get: { viewModel.filter.modelSearchText },
                            set: { text in
                                viewModel.applyFilterChange { $0.modelSearchText = text }
                            }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))

                    if !viewModel.filter.modelSearchText.isEmpty {
                        Button {
                            viewModel.applyFilterChange { $0.modelSearchText = "" }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(TokenBarTheme.cardBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(TokenBarTheme.cardBorder, lineWidth: 0.75)
                )

                let isModelFiltered = viewModel.filter.selectedModel != nil
                Menu {
                    Button {
                        viewModel.applyFilterChange { $0.selectedModel = nil }
                    } label: {
                        if viewModel.filter.selectedModel == nil {
                            Label("全部模型", systemImage: "checkmark")
                        } else {
                            Text("全部模型")
                        }
                    }

                    if !viewModel.snapshot.availableModels.isEmpty {
                        Divider()
                        ForEach(viewModel.snapshot.availableModels, id: \.self) { model in
                            Button {
                                viewModel.applyFilterChange { $0.selectedModel = model }
                            } label: {
                                if viewModel.filter.selectedModel == model {
                                    Label(model, systemImage: "checkmark")
                                } else {
                                    Text(model)
                                }
                            }
                        }
                    }
                } label: {
                    Text(viewModel.filter.selectedModel ?? "全部模型")
                        .font(.system(size: 11, weight: isModelFiltered ? .semibold : .medium))
                        .foregroundStyle(isModelFiltered ? TokenBarTheme.primaryForeground : Color.primary.opacity(0.85))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 116, alignment: .leading)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    isModelFiltered ? TokenBarTheme.primaryFill : TokenBarTheme.cardBackground,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isModelFiltered ? Color.clear : TokenBarTheme.cardBorder, lineWidth: 0.75)
                )

                if hasActiveEntityFilter {
                    Button {
                        viewModel.clearFilters()
                    } label: {
                        Text("重置")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("清除 Agent 与模型筛选条件")
                }
            }
        }
    }

    private var customDateRangeSection: some View {
        let isEditingStart = viewModel.expandedCustomDateEditor == "start"
        let isEditingEnd = viewModel.expandedCustomDateEditor == "end"

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                customDateButton(
                    dateText: DateStringCodec.format(viewModel.filter.customStartDate),
                    isActive: isEditingStart
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        if isEditingStart {
                            viewModel.expandedCustomDateEditor = nil
                        } else {
                            viewModel.displayedCalendarMonth = viewModel.filter.customStartDate
                            viewModel.expandedCustomDateEditor = "start"
                        }
                    }
                }

                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)

                customDateButton(
                    dateText: DateStringCodec.format(viewModel.filter.customEndDate),
                    isActive: isEditingEnd
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        if isEditingEnd {
                            viewModel.expandedCustomDateEditor = nil
                        } else {
                            viewModel.displayedCalendarMonth = viewModel.filter.customEndDate
                            viewModel.expandedCustomDateEditor = "end"
                        }
                    }
                }
            }

            if isEditingStart || isEditingEnd {
                CompactCalendarView(
                    displayedMonth: $viewModel.displayedCalendarMonth,
                    startDate: viewModel.filter.customStartDate,
                    endDate: viewModel.filter.customEndDate,
                    activeTarget: isEditingStart ? "start" : "end",
                    onSelectDate: { picked in
                        viewModel.applyFilterChange { filter in
                            if isEditingStart {
                                filter.customStartDate = picked
                                if picked > filter.customEndDate {
                                    filter.customEndDate = picked
                                }
                            } else {
                                filter.customEndDate = picked
                                if picked < filter.customStartDate {
                                    filter.customStartDate = picked
                                }
                            }
                        }
                        withAnimation(.easeInOut(duration: 0.15)) {
                            viewModel.expandedCustomDateEditor = nil
                        }
                    },
                    onDismiss: {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            viewModel.expandedCustomDateEditor = nil
                        }
                    }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func customDateButton(
        dateText: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isActive ? TokenBarTheme.primaryForeground.opacity(0.9) : .secondary)

                Text(dateText)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isActive ? TokenBarTheme.primaryForeground : .primary)

                Spacer(minLength: 2)

                Image(systemName: isActive ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isActive ? TokenBarTheme.primaryForeground.opacity(0.8) : Color.secondary.opacity(0.65))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .frame(maxWidth: .infinity)
            .background(
                isActive ? TokenBarTheme.primaryFill : TokenBarTheme.cardBackground,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isActive ? Color.clear : TokenBarTheme.cardBorder, lineWidth: 0.75)
            )
            .shadow(color: TokenBarTheme.cardShadow, radius: 2, x: 0, y: 1)
        }
        .buttonStyle(.plain)
    }

    private func agentPill(
        title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .foregroundStyle(isSelected ? TokenBarTheme.primaryForeground : Color.primary.opacity(0.78))
                .background {
                    if isSelected {
                        Capsule()
                            .fill(TokenBarTheme.primaryFill)
                            .shadow(color: Color.black.opacity(0.10), radius: 2, x: 0, y: 1)
                    } else {
                        Capsule()
                            .fill(TokenBarTheme.cardBackground)
                    }
                }
                .overlay(
                    Capsule()
                        .stroke(isSelected ? Color.clear : TokenBarTheme.cardBorder, lineWidth: 0.75)
                )
        }
        .buttonStyle(.plain)
    }
}
