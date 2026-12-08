import Foundation

@main
enum WeatherBriefTests {
    static func main() {
        let iso = ISO8601DateFormatter()
        func date(_ value: String) -> Date { iso.date(from: value)! }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let now = date("2026-12-07T22:50:00Z") // 06:50 in the device timezone.
        let hours = [
            BriefForecastHour(date: date("2026-12-07T23:00:00Z"), condition: "小雪", feels: -2.0),
            BriefForecastHour(date: date("2026-12-08T12:00:00Z"), condition: "阴", feels: nil)
        ]
        let air = BriefAirObservation(observedAt: date("2026-12-07T22:00:00Z"), category: "优")
        let p = WeatherBriefPlan.make(now: now, calendar: cal, city: "渭城区",
                                      enabled: [.morning: 450, .evening: 1215], forecast: hours, air: air)
        assert(p.count == 4)
        assert(p[0].date == date("2026-12-07T23:30:00Z"))
        assert(p[1].date == date("2026-12-08T12:15:00Z"))
        assert(p[0].title == "早间天气报" && p[1].title == "晚间天气报")
        assert(p[0].body == "渭城区 · 小雪｜体感 −2 °C｜空气质量：优（06:00 观测）")
        assert(p[1].body.contains("体感暂无数据") && p[1].body.contains("空气质量暂无近期观测"))
        let withoutObservation = BriefAirObservation(observedAt: now, category: "良", isFetchTime: true, validUntil: now.addingTimeInterval(3600))
        let fresh = WeatherBriefPlan.make(now: now, calendar: cal, city: "渭城区",
                                          enabled: [.morning: 450, .evening: 1215], forecast: hours, air: withoutObservation)
        assert(fresh[0].body.contains("空气质量：良（06:50 获取）"))
        assert(fresh[1].body.contains("空气质量暂无近期观测"))

        assert(p[2].body == "渭城区 · 暂无该时段预报。打开晴屿天气刷新。", "Don't copy stale weather into uncovered days")
        assert(Set(p.map(\.id)).count == 4)
        assert(p.allSatisfy { $0.id.hasPrefix(WeatherBriefPlan.prefix) && !$0.id.hasPrefix("qingyu-local-weather-") })
        assert(WeatherBriefPlan.make(now: now, calendar: cal, city: "咸阳", enabled: [:], forecast: hours, air: air).isEmpty)
        let single = WeatherBriefPlan.make(now: now, calendar: cal, city: "咸阳",
                                           enabled: [.evening: 20 * 60 + 1], forecast: hours, air: air)
        assert(single.count == 2 && single.allSatisfy { $0.title == "晚间天气报" })
        assert(single.first?.date == date("2026-12-08T12:01:00Z"))
        assert(!single[0].body.contains("小雪"))
        assert(BriefPeriod.morning.defaultMinute == 450 && BriefPeriod.evening.defaultMinute == 1230)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let dst = WeatherBriefPlan.make(now: date("2026-03-07T23:00:00Z"), calendar: cal, city: "测试",
                                        enabled: [.morning: 2 * 60 + 30], forecast: [], air: nil)
        assert(dst.count == 2 && dst[1].date > dst[0].date)
        let repeated = WeatherBriefPlan.make(now: date("2026-11-01T03:00:00Z"), calendar: cal, city: "测试",
                                             enabled: [.morning: 60 + 30], forecast: [], air: nil)
        assert(repeated.count == 2 && !cal.isDate(repeated[0].date, inSameDayAs: repeated[1].date))
        print("PASS: weather brief opt-in settings, separate local times, forecast matching, AQI observation expiry, no-data fallback, DST, scoped IDs")
    }
}
