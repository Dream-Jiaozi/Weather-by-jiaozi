import Foundation
import CoreFoundation

enum RegularWeatherProvider: String, CaseIterable, Codable, Sendable {
    case china, openMeteo, qWeather

    var name: String {
        switch self { case .china: "华风爱科 · 中国天气通"; case .openMeteo: "Open-Meteo"; case .qWeather: "和风天气" }
    }
    var website: URL {
        switch self {
        case .china: URL(string: "https://platform.weathercn.com/")!
        case .openMeteo: URL(string: "https://open-meteo.com/")!
        case .qWeather: URL(string: "https://www.qweather.com/")!
        }
    }
    var needsKey: Bool { self == .china }

    func apiKey(_ chinaKey: String) -> String { needsKey ? chinaKey : "" }
    func cacheFields(cityID: String, chinaKey: String, qIdentity: String = "") -> [String] {
        [rawValue, cityID, self == .qWeather ? qIdentity : apiKey(chinaKey)]
    }
}


struct MetricReading<T: Codable & Sendable>: Codable, Sendable {
    let value: T
    let isOpenMeteoSupplement: Bool
    let isLocalEstimate: Bool

    init(_ value: T, supplement: Bool = false, local: Bool = false) {
        self.value = value
        self.isOpenMeteoSupplement = supplement
        self.isLocalEstimate = local
    }
}

enum WeatherMeasure: CaseIterable, Hashable, Codable, Sendable {
    case feelsLike, humidity, windSpeed, windDirection, windGust, visibility, pressure, uv, recentHourRain, recentDayRain
}

enum DailyMeasure: CaseIterable, Hashable, Codable, Sendable {
    case average, precipitation, maximumUV, chance
}

struct DailyMetricReport: Codable, Sendable {
    let date: String
    var values: [DailyMeasure: MetricReading<Double>] = [:]
    var sunrise: MetricReading<String>?
    var sunset: MetricReading<String>?
    var moon: String?
    var moonIsLocal = false
    var moonAge: Double?
    var moonRise: String?
    var moonSet: String?

    func fillingGaps(from other: DailyMetricReport) -> Self {
        var out = self
        for (field, reading) in other.values where out.values[field] == nil {
            out.values[field] = .init(reading.value, supplement: true)
        }
        if out.sunrise == nil, let sunrise = other.sunrise { out.sunrise = .init(sunrise.value, supplement: true) }
        if out.sunset == nil, let sunset = other.sunset { out.sunset = .init(sunset.value, supplement: true) }
        return out
    }
}

struct WeatherMetrics: Codable, Sendable {
    var current: [WeatherMeasure: MetricReading<Double>] = [:]
    var days: [DailyMetricReport] = []
    var air: AirQualityCN?
    var pressureName = "气压（基准未注明）"
    var day: DailyMetricReport? { days.first }

    var needsSupplement: Bool {
        let comparable: [WeatherMeasure] = [.feelsLike, .humidity, .windSpeed, .windDirection, .windGust, .visibility, .pressure, .uv]
        return comparable.contains { current[$0] == nil } || days.isEmpty || days.contains { day in
            DailyMeasure.allCases.contains { day.values[$0] == nil } || day.sunrise == nil || day.sunset == nil
        }
    }

    func fillingGaps(from other: WeatherMetrics) -> Self {
        var out = self
        for (field, reading) in other.current where out.current[field] == nil {
            // Model products must not stand in for observed past precipitation.
            guard field != .recentHourRain && field != .recentDayRain else { continue }
            out.current[field] = .init(reading.value, supplement: true)
            if field == .pressure { out.pressureName = other.pressureName }
        }
        out.days = out.days.map { original in
            other.days.first { $0.date == original.date }.map { original.fillingGaps(from: $0) } ?? original
        }
        return out
    }
}

struct WeatherAlert: Identifiable, Codable, Sendable {
    var id: String
    var title: String
    var source: String
    var detail: String
    var severity: String? = nil
    var expiresAt: Date? = nil
    var issuedAt: Date? = nil
    var instruction: String? = nil
    var eventName: String? = nil

    var compactEventName: String {
        let heading = " " + title.split(whereSeparator: \.isWhitespace).joined(separator: " ") + " "
        let localized = eventName?.split(whereSeparator: \.isWhitespace).joined(separator: " ") ?? ""
        let hasChinese = { (text: String) in text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }
        if !localized.isEmpty && (hasChinese(localized) || !hasChinese(heading)) { return localized }
        let raw = heading.trimmingCharacters(in: .whitespacesAndNewlines)
        if let publish = raw.range(of: "发布", options: .backwards) {
            let left = raw[..<publish.lowerBound], right = raw[publish.upperBound...]
            let event = right.trimmingCharacters(in: .whitespacesAndNewlines)
            if (left.contains("气象台") || left.contains("发布中心")) && !event.isEmpty { return event }
        }
        return raw
    }

    static func compactEventNames(_ alerts: [WeatherAlert]) -> [String] {
        var seen = Set<String>()
        return alerts.map(\.compactEventName).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

struct AirQualityCN: Codable, Sendable {
    var index: Int
    var updated: String?
    var pollutants: [String: Double]
    var observedAt: Date? = nil
    var pollutantUnits: [String: String] = [:]
    var providerDisplay: String? = nil
    var attributions: [String] = []
    var displayValue: String { providerDisplay.flatMap { $0.isEmpty ? nil : $0 } ?? String(index) }

    var category: String {
        switch index {
        case ...50: return "优"
        case ...100: return "良"
        case ...150: return "轻度污染"
        case ...200: return "中度污染"
        case ...300: return "重度污染"
        default: return "严重污染"
        }
    }
}

enum MetricsDecoder {
    typealias JSON = [String: Any]
    static let openCurrent = "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day,wind_direction_10m,wind_gusts_10m,visibility,surface_pressure,uv_index"
    static let openDaily = "weather_code,temperature_2m_min,temperature_2m_max,precipitation_probability_max,temperature_2m_mean,precipitation_sum,uv_index_max,sunrise,sunset"

    static func openMeteo(current n: JSON, daily d: JSON) -> WeatherMetrics {
        var x = WeatherMetrics(pressureName: "地面气压")
        let fields: [(WeatherMeasure, String, ClosedRange<Double>, Double)] = [
            (.feelsLike, "apparent_temperature", -150...100, 1), (.humidity, "relative_humidity_2m", 0...100, 1),
            (.windSpeed, "wind_speed_10m", 0...800, 1), (.windDirection, "wind_direction_10m", 0...360, 1),
            (.windGust, "wind_gusts_10m", 0...800, 1), (.visibility, "visibility", 0...1_000_000, 0.001),
            (.pressure, "surface_pressure", 250...1150, 1), (.uv, "uv_index", 0...40, 1)
        ]
        for (field, key, range, scale) in fields {
            if let v = valid(n[key], range) { x.current[field] = .init(v * scale) }
        }
        let dates = d["time"] as? [String] ?? []
        let daily: [(DailyMeasure, String, ClosedRange<Double>)] = [
            (.average, "temperature_2m_mean", -150...100), (.precipitation, "precipitation_sum", 0...5000),
            (.maximumUV, "uv_index_max", 0...40), (.chance, "precipitation_probability_max", 0...100)
        ]
        x.days = dates.enumerated().map { i, date in
            var day = DailyMetricReport(date: date)
            for (field, key, range) in daily {
                if let v = valid(item(d[key], i), range) { day.values[field] = .init(v) }
            }
            day.sunrise = displayClock(item(d["sunrise"], i)).map { .init($0) }
            day.sunset = displayClock(item(d["sunset"], i)).map { .init($0) }
            return day
        }
        return x
    }

    static func weatherCN(current n: JSON, daily d: JSON) -> WeatherMetrics {
        var x = WeatherMetrics()
        let wind = n["Wind"] as? JSON
        let direction = wind?["Direction"] as? JSON
        let gust = n["WindGust"] as? JSON
        let precip = n["PrecipitationSummary"] as? JSON
        let reads: [(WeatherMeasure, Double?)] = [
            (.feelsLike, metric(n["RealFeelTemperature"], unit: .celsius, range: -150...100)),
            (.humidity, valid(n["RelativeHumidity"], 0...100)),
            (.windSpeed, metric(wind?["Speed"], unit: .kmph, range: 0...800)),
            (.windDirection, valid(direction?["Degrees"], 0...360)),
            (.windGust, metric(gust?["Speed"], unit: .kmph, range: 0...800)),
            (.visibility, metric(n["Visibility"], unit: .km, range: 0...1000)),
            (.pressure, metric(n["Pressure"], unit: .hPa, range: 250...1150)),
            (.uv, valid(n["UVIndex"], 0...40)),
            (.recentHourRain, metric(precip?["PastHour"] ?? n["Precip1hr"], unit: .mm, range: 0...2000)),
            (.recentDayRain, metric(precip?["Past24Hours"], unit: .mm, range: 0...5000))
        ]
        for (field, value) in reads {
            if let value { x.current[field] = .init(value) }
        }
        x.days = (d["DailyForecasts"] as? [JSON] ?? []).compactMap { row in
            guard let dateField = row["Date"] as? String, dateField.count >= 10 else { return nil }
            var day = DailyMetricReport(date: String(dateField.prefix(10)))
            let temperature = row["Temperature"] as? JSON
            let sunlight = row["Sun"] as? JSON
            let moon = row["Moon"] as? JSON
            let weatherDay = row["Day"] as? JSON, weatherNight = row["Night"] as? JSON
            let dayAmt = measure(weatherDay?["TotalLiquid"], unit: .mm, range: 0...5000)
            let nightAmt = measure(weatherNight?["TotalLiquid"], unit: .mm, range: 0...5000)
            if let dayAmt, let nightAmt, dayAmt + nightAmt <= 5000 {
                day.values[.precipitation] = .init(dayAmt + nightAmt)
            }
            if let mean = measure(temperature?["Average"], unit: .celsius, range: -150...100) {
                day.values[.average] = .init(mean)
            }
            if let chance = [weatherDay, weatherNight].compactMap({ valid($0?["PrecipitationProbability"], 0...100) }).max() {
                day.values[.chance] = .init(chance)
            }
            let sunshine = (row["AirAndPollen"] as? [JSON])?.first { $0["Name"] as? String == "UVIndex" }
            day.values[.maximumUV] = valid(sunshine?["Value"], 0...40).map { .init($0) }
            day.sunrise = displayClock(sunlight?["Rise"]).map { .init($0) }
            day.sunset = displayClock(sunlight?["Set"]).map { .init($0) }
            day.moon = (moon?["Phase"] as? String).flatMap { knownMoon[$0] }
            day.moonAge = valid(moon?["Age"], 0...30)
            day.moonRise = displayClock(moon?["Rise"])
            day.moonSet = displayClock(moon?["Set"])
            return day
        }
        return x
    }

    static func aqCN(_ response: Any) -> AirQualityCN? {
        let doc = response as? JSON ?? (response as? [JSON])?.first
        guard let doc, let index = valid(doc["Index"], 0...500), index.rounded() == index else { return nil }
        let keys = ["ParticulateMatter2_5":"PM2.5", "ParticulateMatter10":"PM10", "Ozone":"O₃",
                    "NitrogenDioxide":"NO₂", "SulfurDioxide":"SO₂", "CarbonMonoxide":"CO"]
        var pollutants: [String: Double] = [:]
        for (field, title) in keys {
            if let v = valid(doc[field], 0...100_000) { pollutants[title] = v }
        }
        let date = (doc["Date"] as? String).flatMap { text -> String? in
            guard let time = displayClock(text) else { return nil }
            return "\(text.prefix(10)) \(time)"
        }
        let timestamp = valid(doc["EpochDate"], 0...9_999_999_999).map { Date(timeIntervalSince1970: $0) }
            ?? (doc["Date"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        return AirQualityCN(index: Int(index), updated: date, pollutants: pollutants, observedAt: timestamp)
    }

    static func cardinal(_ degrees: Double) -> String {
        let point = Int((degrees / 22.5).rounded()) % 16
        let names = ["北", "北东北", "东北", "东东北", "东", "东东南", "东南", "南东南",
                     "南", "南西南", "西南", "西西南", "西", "西西北", "西北", "北西北"]
        return names[point] + "风"
    }

    static func estimatedMoon(_ date: Date) -> (name: String, symbol: String) {
        // Uniform synodic-cycle approximation from UTC 2000-01-06 18:14 new moon.
        // Use only a broad phase; never present these as astronomical event times.
        let epoch = 947_182_440.0
        let cycle = 29.530588853 * 86400.0
        let raw = (date.timeIntervalSince1970 - epoch).truncatingRemainder(dividingBy: cycle) / cycle
        let phase = raw < 0 ? raw + 1 : raw
        let index = Int((phase * 8).rounded()) % 8
        return (phases[index], moonIcons[index])
    }

    static let phases = ["朔月", "娥眉月", "上弦月", "盈凸月", "满月", "亏凸月", "下弦月", "残月"]
    static let moonIcons = ["moonphase.new.moon", "moonphase.waxing.crescent", "moonphase.first.quarter",
                            "moonphase.waxing.gibbous", "moonphase.full.moon", "moonphase.waning.gibbous",
                            "moonphase.last.quarter", "moonphase.waning.crescent"]
    static let knownMoon: [String: String] = [
        "New": "朔月", "NewMoon": "朔月", "WaxingCrescent": "娥眉月", "First": "上弦月", "FirstQuarter": "上弦月",
        "WaxingGibbous": "盈凸月", "Full": "满月", "FullMoon": "满月", "WaningGibbous": "亏凸月",
        "Last": "下弦月", "LastQuarter": "下弦月", "ThirdQuarter": "下弦月", "WaningCrescent": "残月"
    ]

    static func displayClock(_ value: Any?) -> String? {
        guard let str = value as? String, str.count >= 16, str.dropFirst(10).first == "T" else { return nil }
        let time = String(str.dropFirst(11).prefix(5))
        guard time.range(of: "^(?:[01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil else { return nil }
        return time
    }
    private static func valid(_ value: Any?, _ range: ClosedRange<Double>) -> Double? {
        let n: Double?
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { n = number.doubleValue }
        else if let string = value as? String { n = Double(string) }
        else { n = nil }
        guard let n, n.isFinite, range.contains(n) else { return nil }
        return n
    }
    private static func item(_ raw: Any?, _ i: Int) -> Any? {
        guard let items = raw as? [Any], items.indices.contains(i) else { return nil }
        return items[i]
    }
    private enum Unit: String { case mm, celsius = "c", hPa = "hpa", km, kmph = "km/h" }
    private static func metric(_ raw: Any?, unit: Unit, range: ClosedRange<Double>) -> Double? {
        measure((raw as? JSON)?["Metric"], unit: unit, range: range)
    }
    private static func measure(_ raw: Any?, unit: Unit, range: ClosedRange<Double>) -> Double? {
        guard let field = raw as? JSON else { return nil }
        let supplied = (field["Unit"] as? String)?.lowercased() ?? unit.rawValue
        if supplied == unit.rawValue || (unit == .hPa && supplied == "mb") {
            return valid(field["Value"], range)
        }
        return nil
    }
}

enum DashboardCalendar {
    static let china = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 28_800)!

    private static func formatter(_ format: String, zone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = zone
        f.dateFormat = format
        f.isLenient = false
        return f
    }

    static func dayKey(_ date: Date, zone: TimeZone = china) -> String {
        formatter("yyyy-MM-dd", zone: zone).string(from: date)
    }

    static func weekday(_ iso: String, now: Date = .now) -> String {
        let f = formatter("yyyy-MM-dd", zone: china)
        if iso == f.string(from: now) { return "今天" }
        guard let date = f.date(from: iso), f.string(from: date) == iso else { return iso }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = china
        return ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][calendar.component(.weekday, from: date) - 1]
    }

    static func clock(_ date: Date, zone: TimeZone) -> String {
        formatter("HH:mm", zone: zone).string(from: date)
    }

    static func solarTime(day: String, clock: String, zone: TimeZone) -> Date? {
        let f = formatter("yyyy-MM-dd HH:mm", zone: zone)
        let input = day + " " + clock
        guard let date = f.date(from: input), f.string(from: date) == input else { return nil }
        return date
    }
}

struct WeatherNativeDeck: Equatable {
    enum Slot: Hashable { case location, saved(String) }
    let slots: [Slot]

    init(savedIDs: [String]) {
        var known: Set<String> = []
        let stableIDs = savedIDs.reversed().filter { !$0.isEmpty && known.insert($0).inserted }
        slots = [.location] + Array(stableIDs.prefix(12).reversed()).map(Slot.saved)
    }

    func selection(usesLocation: Bool, savedID: String) -> Slot {
        if usesLocation { return .location }
        let saved = Slot.saved(savedID)
        return slots.contains(saved) ? saved : (slots.dropFirst().first ?? .location)
    }

    static func settledSlot(in slots: [Slot], x: Double, pageWidth: Double) -> Slot? {
        guard !slots.isEmpty, x.isFinite, pageWidth.isFinite, pageWidth > 0 else { return nil }
        // Clamp first so extreme/invalid UIKit offsets cannot overflow an integer conversion.
        let position = min(Double(slots.count - 1), max(0, x / pageWidth))
        return slots[Int(position.rounded())]
    }

    func selectionChange(from current: Slot, to requested: Slot) -> Int? {
        guard requested != current else { return nil }
        return slots.firstIndex(of: requested)
    }
}

enum WeatherLegalConsent {
    static let storageKey = "weather-legal-consent"
    static let version = "1.0"

    enum Route { case intro, agreement, dashboard }

    static func record(at acceptedAt: Date) -> String {
        "\(version)|\(acceptedAt.timeIntervalSince1970)"
    }

    static func isAccepted(_ stored: String) -> Bool {
        let pieces = stored.split(separator: "|", omittingEmptySubsequences: false)
        guard pieces.count == 2, pieces[0] == version,
              let timestamp = Double(pieces[1]), timestamp.isFinite, timestamp > 0 else { return false }
        return true
    }

    static func route(welcomeComplete: Bool, stored: String) -> Route {
        if isAccepted(stored) { return .dashboard }
        return welcomeComplete ? .agreement : .intro
    }
}

struct WeatherBackdropPhase: Equatable {
    var theme = "cloud"

    func receiving(_ icon: String?, moving: Bool) -> Self {
        guard !moving, let icon else { return self }
        return Self(theme: icon)
    }
}

struct WeatherPagerPresentationKey: Equatable {
    let slot: WeatherNativeDeck.Slot
    let city: String?
    let provider: String
    let focus: Bool
    let weatherAt: Date?
    let hourlyAt: Date?
    let airAt: Date?
    let warningsAt: Date?
    let focusedDetails: [String]
}

enum WeatherNoReportPhase: Equatable {
    case loading, needsSetup, unavailable, failed

    init(focused: Bool, scopeMatches: Bool, loading: Bool, needsKey: Bool, failed: Bool) {
        if !focused { self = .loading }
        else if needsKey { self = .needsSetup }
        else if !scopeMatches || loading { self = .loading }
        else if failed { self = .failed }
        else { self = .unavailable }
    }

    var subtitle: String {
        switch self {
        case .loading: "读取天气…"
        case .needsSetup: "尚未配置常规天气数据源"
        case .failed, .unavailable: "暂未获取常规天气"
        }
    }
}

enum WeatherLocationFixPolicy {
    static func retain(authorised: Bool, pagingAway: Bool) -> Bool { authorised && pagingAway }
    static func acceptCallback(active: Bool, authorised: Bool) -> Bool { active && authorised }
}

 
/// Presentation-only rules; raw probabilities remain available in detail views.
enum DashboardWeatherPresentation {
    static func visibleChance(_ chance: Int?, icon: String) -> Int? {
        guard ["rain", "storm", "snow"].contains(icon), let chance, (1...100).contains(chance) else { return nil }
        return chance
    }

    static func dewPoint(temperature: Double, humidity: Double) -> Double? {
        guard temperature.isFinite, (-80...60).contains(temperature),
              humidity.isFinite, humidity > 0, humidity <= 100 else { return nil }
        let a = 17.625, b = 243.04
        let gamma = log(humidity / 100) + a * temperature / (b + temperature)
        let result = b * gamma / (a - gamma)
        return result.isFinite ? min(result, temperature) : nil
    }

    static func uvCategory(_ value: Double) -> String {
        switch value {
        case ..<3: "低"
        case ..<6: "中等"
        case ..<8: "高"
        case ..<11: "很高"
        default: "极高"
        }
    }
}

/// Five completed calendar years of reanalysis, not a 30-year climate normal.
struct HistoricalHighs: Codable, Sendable {
    let firstYear: Int
    let lastYear: Int
    let maximums: [String: Double]

    func average(for date: String) -> Double? {
        guard date.count == 10, firstYear <= lastYear, lastYear - firstYear == 4 else { return nil }
        let suffix = String(date.suffix(6))
        let sample = (firstYear...lastYear).compactMap { maximums["\($0)\(suffix)"] }
        // No comparison based on a partial or sparse response.
        guard sample.count >= 4 else { return nil }
        return sample.reduce(0, +) / Double(sample.count)
    }

    static func decode(dates: [String], values: [Double?], firstYear: Int, lastYear: Int) -> Self? {
        guard firstYear <= lastYear, lastYear - firstYear == 4, dates.count == values.count else { return nil }
        var maximums: [String: Double] = [:]
        for (date, value) in zip(dates, values) {
            guard date.count == 10, let year = Int(date.prefix(4)), (firstYear...lastYear).contains(year),
                  let value, value.isFinite, (-90...65).contains(value) else { continue }
            maximums[date] = value
        }
        guard maximums.count >= 365 * 4 else { return nil }
        return .init(firstYear: firstYear, lastYear: lastYear, maximums: maximums)
    }
}
