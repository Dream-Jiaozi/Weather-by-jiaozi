import Foundation

enum BriefPeriod: String, CaseIterable, Sendable {
    case morning, evening

    var title: String { self == .morning ? "早间天气报" : "晚间天气报" }
    var defaultMinute: Int { self == .morning ? 7 * 60 + 30 : 20 * 60 + 30 }
    var enabledKey: String { "qingyu-brief-enabled-" + rawValue }
    var minuteKey: String { "qingyu-brief-minute-" + rawValue }

    func readMinute(_ defaults: UserDefaults) -> Int {
        normalized(defaults.object(forKey: minuteKey) as? Int ?? defaultMinute)
    }

    func normalized(_ minute: Int) -> Int { min(1439, max(0, minute)) }
}

struct BriefForecastHour: Sendable {
    var date: Date
    var condition: String
    var feels: Double?
}

struct BriefAirObservation: Sendable {
    var observedAt: Date
    var category: String
    var isFetchTime = false
    var validUntil: Date? = nil
}

struct BriefNotificationEntry: Sendable {
    var id: String
    var date: Date
    var title: String
    var body: String
}

enum WeatherBriefPlan {
    static let prefix = "qingyu-local-brief-v1-"
    static let observationFreshness: TimeInterval = 6 * 3600

    static func make(now: Date, calendar: Calendar, city: String,
                     enabled: [BriefPeriod: Int], forecast: [BriefForecastHour], air: BriefAirObservation?) -> [BriefNotificationEntry] {
        var entries: [BriefNotificationEntry] = []
        // Do not add a trigger so close that it expires while pending requests are replaced.
        let firstPossible = now.addingTimeInterval(10)
        for (period, rawMinute) in enabled {
            let minute = period.normalized(rawMinute)
            let today = calendar.startOfDay(for: firstPossible)
            var ordinal = 0
            for offset in 0...2 {
                if ordinal == 2 { break }
                guard let localDay = calendar.date(byAdding: .day, value: offset, to: today),
                      let due = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0,
                                              of: localDay, matchingPolicy: .nextTimePreservingSmallerComponents,
                                              repeatedTimePolicy: .first, direction: .forward),
                      calendar.isDate(due, inSameDayAs: localDay), due > firstPossible else { continue }
                let reading = forecast.filter { $0.date >= now }
                    .min { abs($0.date.timeIntervalSince(due)) < abs($1.date.timeIntervalSince(due)) }
                let closeHour = reading.flatMap { abs($0.date.timeIntervalSince(due)) <= 30 * 60 ? $0 : nil }
                let recentlyObserved = air.flatMap { reading in
                    let age = due.timeIntervalSince(reading.observedAt)
                    let hasNotExpired = reading.validUntil.map { due < $0 } ?? true
                    return hasNotExpired && reading.observedAt <= now && (0...observationFreshness).contains(age) ? reading : nil
                }
                let text = body(city: city, forecast: closeHour, air: recentlyObserved, zone: calendar.timeZone)
                entries.append(.init(id: prefix + period.rawValue + "-" + String(ordinal), date: due, title: period.title, body: text))
                ordinal += 1
            }
        }
        return entries.sorted { $0.date < $1.date }
    }

    private static func body(city: String, forecast: BriefForecastHour?, air: BriefAirObservation?, zone: TimeZone) -> String {
        let location = String(city.trimmingCharacters(in: .whitespacesAndNewlines).prefix(36))
        let name = location.isEmpty ? "当前地区" : location
        guard let forecast else { return "\(name) · 暂无该时段预报。打开晴屿天气刷新。" }
        let conditionText = forecast.condition.trimmingCharacters(in: .whitespacesAndNewlines)
        let condition = conditionText.isEmpty || conditionText == "未知" ? "天气暂无数据" : String(conditionText.prefix(22))
        let feels = forecast.feels.flatMap { $0.isFinite && abs($0) < 150 ? Int($0.rounded()) : nil }
        let feelsText = feels.map { "体感 \($0 < 0 ? "−" : "")\(abs($0)) °C" } ?? "体感暂无数据"
        let airText = air.map { reading in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.calendar = Calendar(identifier: .gregorian)
            f.timeZone = zone
            f.dateFormat = "HH:mm"
            let timeType = reading.isFetchTime ? "获取" : "观测"
            return "空气质量：\(reading.category)（\(f.string(from: reading.observedAt)) \(timeType)）"
        } ?? "空气质量暂无近期观测"
        return "\(name) · \(condition)｜\(feelsText)｜\(airText)"
    }
}
