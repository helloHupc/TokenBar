import SwiftUI

/// Bespoke, full-width, range-aware SwiftUI calendar designed to match TokenBar's Airy Graphite theme.
struct CompactCalendarView: View {
    @Binding var displayedMonth: Date
    let startDate: Date
    let endDate: Date
    let activeTarget: String // "start" or "end"
    let onSelectDate: (Date) -> Void
    let onDismiss: () -> Void

    private let calendar: Calendar = {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday-first
        return cal
    }()

    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]

    private var todayStart: Date {
        calendar.startOfDay(for: Date())
    }

    private var normalizedStart: Date {
        calendar.startOfDay(for: min(startDate, endDate))
    }

    private var normalizedEnd: Date {
        calendar.startOfDay(for: max(startDate, endDate))
    }

    private var monthTitle: String {
        let comps = calendar.dateComponents([.year, .month], from: displayedMonth)
        return "\(comps.year ?? 2026)年 \(comps.month ?? 1)月"
    }

    private var canGoNextMonth: Bool {
        guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart(for: displayedMonth)) else {
            return false
        }
        return nextMonth <= monthStart(for: todayStart)
    }

    var body: some View {
        VStack(spacing: 8) {
            // Header: Month navigation + Today shortcut + Done
            HStack(spacing: 6) {
                Button {
                    shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 24, height: 24)
                        .background(TokenBarTheme.controlTrack, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)

                Text(monthTitle)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .frame(minWidth: 78)

                Button {
                    shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(canGoNextMonth ? Color.primary : Color.secondary.opacity(0.35))
                        .frame(width: 24, height: 24)
                        .background(TokenBarTheme.controlTrack, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canGoNextMonth)

                Spacer()

                Button("今天") {
                    displayedMonth = todayStart
                    onSelectDate(todayStart)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(TokenBarTheme.controlTrack, in: Capsule())

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(TokenBarTheme.controlTrack, in: Circle())
                }
                .buttonStyle(.plain)
            }

            // Weekday labels
            let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(weekdays, id: \.self) { day in
                    Text(day)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(height: 18)
                }

                ForEach(Array(monthGridDays().enumerated()), id: \.offset) { _, maybeDate in
                    if let date = maybeDate {
                        dayCell(for: date)
                    } else {
                        Color.clear.frame(height: 26)
                    }
                }
            }
        }
        .padding(11)
        .tokenBarCard(cornerRadius: 11)
    }

    private func dayCell(for date: Date) -> some View {
        let day = calendar.startOfDay(for: date)
        let isFuture = day > todayStart
        let isStart = calendar.isDate(day, inSameDayAs: normalizedStart)
        let isEnd = calendar.isDate(day, inSameDayAs: normalizedEnd)
        let isEndpoint = isStart || isEnd
        let isInRange = day > normalizedStart && day < normalizedEnd
        let isToday = calendar.isDate(day, inSameDayAs: todayStart)
        let dayNumber = calendar.component(.day, from: day)

        return Button {
            guard !isFuture else { return }
            onSelectDate(day)
        } label: {
            Text("\(dayNumber)")
                .font(.system(size: 11.5, weight: isEndpoint ? .semibold : (isToday ? .semibold : .regular), design: .rounded))
                .monospacedDigit()
                .foregroundStyle(
                    isFuture
                        ? Color.secondary.opacity(0.32)
                        : (isEndpoint ? TokenBarTheme.primaryForeground : Color.primary)
                )
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background {
                    if isEndpoint {
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(TokenBarTheme.primaryFill)
                    } else if isInRange {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(TokenBarTheme.controlTrack)
                    }
                }
                .overlay {
                    if isToday && !isEndpoint {
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .stroke(TokenBarTheme.primaryFill.opacity(0.45), lineWidth: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }

    private func monthStart(for date: Date) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? date
    }

    private func shiftMonth(by delta: Int) {
        if let updated = calendar.date(byAdding: .month, value: delta, to: monthStart(for: displayedMonth)) {
            withAnimation(.easeInOut(duration: 0.14)) {
                displayedMonth = updated
            }
        }
    }

    private func monthGridDays() -> [Date?] {
        let firstOfMonth = monthStart(for: displayedMonth)
        guard let range = calendar.range(of: .day, in: .month, for: firstOfMonth) else {
            return []
        }

        // Convert Gregorian weekday (1=Sun ... 7=Sat) to Monday-first offset (0=Mon ... 6=Sun).
        let firstWeekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingBlanks = (firstWeekday + 5) % 7

        var cells: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for day in range {
            if let d = calendar.date(byAdding: .day, value: day - 1, to: firstOfMonth) {
                cells.append(d)
            }
        }
        return cells
    }
}
