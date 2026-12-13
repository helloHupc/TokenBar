import Foundation

public enum DateStringCodec {
    public static func format(_ date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    public static func parse(_ string: String, calendar: Calendar = .current) -> Date? {
        let parts = string.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = calendar
        comps.year = y
        comps.month = m
        comps.day = d
        return calendar.date(from: comps)
    }

    public static func shortLabel(_ dateString: String) -> String {
        let parts = dateString.split(separator: "-")
        guard parts.count == 3 else { return dateString }
        return "\(parts[1])/\(parts[2])"
    }
}

public enum UsageFormatters {
    public static func formatTokens(_ count: Int64) -> String {
        let absVal = Double(abs(count))
        let sign = count < 0 ? "-" : ""
        switch absVal {
        case 1_000_000_000...:
            return "\(sign)\(String(format: "%.2fB", absVal / 1_000_000_000))"
        case 1_000_000...:
            let val = absVal / 1_000_000
            return "\(sign)\(String(format: val >= 100 ? "%.1fM" : "%.2fM", val))"
        case 1_000...:
            let val = absVal / 1_000
            return "\(sign)\(String(format: val >= 100 ? "%.0fK" : "%.1fK", val))"
        default:
            return "\(count)"
        }
    }

    public static func formatTokensExact(_ count: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }

    public static func formatCostUSD(_ cost: Double) -> String {
        if cost == 0 {
            return "$0.00"
        }
        if cost < 0.01 {
            return String(format: "$%.4f", cost)
        }
        if cost < 100 {
            return String(format: "$%.2f", cost)
        }
        return String(format: "$%.1f", cost)
    }

    public static func formatPercent(_ ratio: Double) -> String {
        String(format: "%.0f%%", max(0, min(1, ratio)) * 100)
    }

    public static func formatRelativeSync(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "尚未同步" }
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 10 { return "刚刚同步" }
        if seconds < 60 { return "\(seconds) 秒前同步" }
        let mins = seconds / 60
        if mins < 60 { return "\(mins) 分钟前同步" }
        let hours = mins / 60
        if hours < 24 { return "\(hours) 小时前同步" }
        return "\(hours / 24) 天前同步"
    }
}
