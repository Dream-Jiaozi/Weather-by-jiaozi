import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct DashboardWeatherCredits: Equatable {
    let brands: [RegularWeatherProvider]
    let qMetadata: [String]
    private let weatherBrand: RegularWeatherProvider?
    private let hourlyBrand: RegularWeatherProvider?
    private let hasAir: Bool
    private let hasWarnings: Bool

    init(weatherSource: String?, hourlySource: String?, weatherMetadata: [String], hourlyMetadata: [String],
         airMetadata: [String]?, warningMetadata: [String]?) {
        let qName = RegularWeatherProvider.qWeather.name
        weatherBrand = RegularWeatherProvider.allCases.first { $0.name == weatherSource }
        hourlyBrand = RegularWeatherProvider.allCases.first { $0.name == hourlySource }
        hasAir = airMetadata != nil
        hasWarnings = warningMetadata != nil
        brands = RegularWeatherProvider.allCases.filter {
            $0.name == weatherSource || $0.name == hourlySource ||
            ($0 == .qWeather && (airMetadata != nil || warningMetadata != nil))
        }
        qMetadata = QWeatherAttribution.exactLines(
            (weatherSource == qName ? weatherMetadata : []) + (hourlySource == qName ? hourlyMetadata : [])
                + (airMetadata ?? []) + (warningMetadata ?? [])
        )
    }

    func label(for brand: RegularWeatherProvider) -> String? {
        guard brands.contains(brand) else { return nil }
        if brand == .qWeather && brands == [.qWeather] && weatherBrand == .qWeather {
            return "数据由和风天气提供"
        }
        var modules: [String] = []
        if weatherBrand == brand { modules.append("常规天气") }
        if hourlyBrand == brand && hourlyBrand != weatherBrand { modules.append("逐小时预报") }
        if brand == .qWeather && hasAir { modules.append("空气质量") }
        if brand == .qWeather && hasWarnings { modules.append("气象预警") }
        let scopes = modules.count > 1 ? modules.dropLast().joined(separator: "、") + "和" + (modules.last ?? "") : (modules.first ?? "")
        let name = brand == .china ? "中国天气（华风爱科）" : brand.name
        return scopes + "由" + name + "提供"
    }
}

enum QWeatherAttribution {
    static func exactLines(_ values: [String]) -> [String] {
        var seen = Set<Data>()
        return values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && seen.insert(Data($0.utf8)).inserted }
    }

    static func compactOfficialURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw), url.absoluteString == raw, url.scheme == "https",
              let host = url.host, ["developer.qweather.com", "dev.qweather.com"].contains(host.lowercased()),
              url.user == nil, url.password == nil, url.port == nil, url.fragment == nil, url.query == nil,
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.path,
              ["/attribution.html", "/docs/terms/attribution/", "/en/docs/terms/attribution/"].contains(path) else { return nil }
        return url
    }

    static func isOfficial(_ host: String) -> Bool {
        let host = host.lowercased()
        return host == "qweather.com" || host.hasSuffix(".qweather.com")
    }
    static func label(_ raw: String, url: URL) -> String {
        url.host.map(isOfficial) == true ? "前往和风天气" : raw
    }
}

struct QWeatherConfig: Equatable, Sendable {
    let host: String
    let key: String

    init?(host: String, key: String) {
        let raw = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = raw.hasPrefix("https://") ? raw : "https://" + raw
        guard let url = URLComponents(string: candidate), url.scheme == "https", let host = url.host,
              url.path.isEmpty || url.path == "/",
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
              host.utf8.count <= 253,
              host.range(of: "^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+qweatherapi\\.com$", options: .regularExpression) != nil,
              (4...256).contains(clean.utf8.count), clean.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        self.host = host
        self.key = clean
    }

    func request(lat: Double, lon: Double) -> URLRequest? {
        request(lat: lat, lon: lon, warnings: false)
    }

    func warningRequest(lat: Double, lon: Double) -> URLRequest? {
        request(lat: lat, lon: lon, warnings: true)
    }

    enum WeatherProduct: String, CaseIterable { case current, daily, hourly }

    func forecastRequest(_ kind: WeatherProduct, lat: Double, lon: Double, days: Int = 10) -> URLRequest? {
        guard let pair = Self.coordinates(lat: lat, lon: lon) else { return nil }
        var url = URLComponents()
        url.scheme = "https"; url.host = host
        url.path = "/weather/v1/" + kind.rawValue + "/" + pair
        var query = [URLQueryItem(name: "localTime", value: "true"), URLQueryItem(name: "lang", value: "zh")]
        if kind == .daily { query.append(.init(name: "days", value: String(days))) }
        if kind == .hourly { query.append(.init(name: "hours", value: "24")) }
        url.queryItems = query
        guard let endpoint = url.url else { return nil }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(key, forHTTPHeaderField: "X-QW-Api-Key")
        return request
    }

    private func request(lat: Double, lon: Double, warnings: Bool) -> URLRequest? {
        guard let pair = Self.coordinates(lat: lat, lon: lon) else { return nil }
        var url = URLComponents()
        url.scheme = "https"; url.host = host
        url.path = (warnings ? "/weatheralert/v1/current/" : "/airquality/v1/current/") + pair
        url.queryItems = (warnings ? [URLQueryItem(name: "localTime", value: "true")] : [])
            + [URLQueryItem(name: "lang", value: "zh")]
        guard let endpoint = url.url else { return nil }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(key, forHTTPHeaderField: "X-QW-Api-Key")
        return request
    }

    static func coordinates(lat: Double, lon: Double) -> String? {
        guard lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180 else { return nil }
        func rounded(_ v: Double) -> String {
            let value = (v * 100).rounded() / 100
            return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value == 0 ? 0 : value)
        }
        return rounded(lat) + "/" + rounded(lon)
    }
}

enum QWeatherAirError: LocalizedError {
    case location, denied, quota, badResponse, unavailableCN, horizonUnavailable
    var errorDescription: String? {
        switch self {
        case .location: return "和风天气无法使用此地的坐标。"
        case .denied: return "和风天气未授权，请检查 API Host、Key 和对应接口权限。"
        case .quota: return "和风天气请求额度已用完，请稍后再试。"
        case .badResponse: return "和风天气暂不可用，请稍后再试。"
        case .unavailableCN: return "和风天气没有返回该地区的中国 AQI。"
        case .horizonUnavailable: return "当前和风套餐不支持所请求的预报天数。"
        }
    }
}

enum QWeatherAir {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.timeoutIntervalForResource = 15
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        return URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func fetch(config: QWeatherConfig, lat: Double, lon: Double) async throws -> AirQualityCN {
        let bytes = try await payload(config.request(lat: lat, lon: lon))
        do { return try decode(bytes) }
        catch let e as QWeatherAirError { throw e }
        catch { throw QWeatherAirError.badResponse }
    }

    static func fetchWarnings(config: QWeatherConfig, lat: Double, lon: Double) async throws -> QWeatherWarningBatch {
        let bytes = try await payload(config.warningRequest(lat: lat, lon: lon))
        do { return try QWeatherWarningBatch.decode(bytes) }
        catch { throw QWeatherAirError.badResponse }
    }

    static func forecastPayload(config: QWeatherConfig, kind: QWeatherConfig.WeatherProduct, lat: Double, lon: Double) async throws -> Data {
        do {
            return try await payload(config.forecastRequest(kind, lat: lat, lon: lon), checkHorizon: kind == .daily)
        } catch QWeatherAirError.horizonUnavailable where kind == .daily {
            return try await payload(config.forecastRequest(kind, lat: lat, lon: lon, days: 7))
        }
    }

    static func explicitlyDeniedForecastHorizon(status: Int, bytes: Data) -> Bool {
        guard [400, 403].contains(status) else { return false }
        let text = String(decoding: bytes.prefix(2048), as: UTF8.self).lowercased()
        return text.range(of: #"days|forecast horizon|forecast length|预报天|预报时长"#, options: .regularExpression) != nil
            && text.range(of: #"not supported|unavailable|not allowed|plan|subscription|不支持|权限|套餐"#, options: .regularExpression) != nil
    }

    private static func payload(_ validRequest: URLRequest?, checkHorizon: Bool = false) async throws -> Data {
        guard let request = validRequest else { throw QWeatherAirError.location }
        do {
            let (bytes, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw QWeatherAirError.badResponse }
            if checkHorizon && explicitlyDeniedForecastHorizon(status: http.statusCode, bytes: bytes) { throw QWeatherAirError.horizonUnavailable }
            switch http.statusCode {
            case 200: break
            case 401, 403: throw QWeatherAirError.denied
            case 429: throw QWeatherAirError.quota
            default: throw QWeatherAirError.badResponse
            }
            guard bytes.count < 500_000 else { throw QWeatherAirError.badResponse }
            return bytes
        } catch let e as QWeatherAirError { throw e }
        catch { try Task.checkCancellation(); throw QWeatherAirError.badResponse }
    }

    static func decode(_ data: Data) throws -> AirQualityCN {
        try parse(JSONDecoder().decode(Packet.self, from: data))
    }

    private struct Packet: Decodable {
        struct Metadata: Decodable { var attributions: [String]? }
        struct Index: Decodable {
            let code: String
            let aqi: Double?
            let aqiDisplay: String?
        }
        struct Pollutant: Decodable {
            struct Concentration: Decodable { let value: Double?; let unit: String? }
            let code: String
            let concentration: Concentration?
        }
        let metadata: Metadata?
        let indexes: [Index]?
        let pollutants: [Pollutant]?
        // The documented current feed may omit observation time; never infer it from receipt.
        let obsTime: String?
    }

    private static func parse(_ packet: Packet) throws -> AirQualityCN {
        let index = packet.indexes?.first { $0.code == "cn-mee" }
        guard let index, let number = index.aqi, number.isFinite, (0...500).contains(number) else {
            throw QWeatherAirError.unavailableCN
        }
        let names = ["pm2p5":"PM2.5", "pm10":"PM10", "o3":"O₃", "co":"CO", "no":"NO",
                     "no2":"NO₂", "so2":"SO₂", "nmhc":"NMHC"]
        var pollutants: [String: Double] = [:]
        var units: [String: String] = [:]
        for poll in packet.pollutants ?? [] {
            guard let key = names[poll.code], let c = poll.concentration, let value = c.value, value.isFinite, value >= 0,
                  let unit = c.unit, !unit.isEmpty else { continue }
            pollutants[key] = value
            units[key] = unit
        }
        let observedAt = packet.obsTime.flatMap { ISO8601DateFormatter().date(from: $0) }
        return AirQualityCN(index: Int(number.rounded()), updated: nil, pollutants: pollutants, observedAt: observedAt,
                            pollutantUnits: units, providerDisplay: index.aqiDisplay,
                            attributions: packet.metadata?.attributions ?? [])
    }
}

struct QWeatherWarningBatch: Codable, Sendable {
    static let cacheTTL: TimeInterval = 5 * 60
    let alerts: [WeatherAlert]
    let attributions: [String]

    private struct Packet: Decodable {
        struct Metadata: Decodable {
            let attributions: [String]?
            let zeroResult: Bool?
        }
        struct Record: Decodable {
            struct Message: Decodable { let code: String?; let supersedes: [String]? }
            struct Color: Decodable { let code: String? }
            struct Event: Decodable { let name: String? }
            let eventType: Event?
            let id: String?
            let senderName: String?
            let issuedTime: String?
            let messageType: Message?
            let urgency: String?
            let color: Color?
            let effectiveTime: String?
            let expireTime: String?
            let headline: String?
            let description: String?
            let instruction: String?

            var kind: String { messageType?.code?.lowercased() ?? "" }
            var cancels: Bool { ["cancel", "revoked", "revoke", "cancelled", "canceled"].contains(kind) }
        }
        let metadata: Metadata
        let alerts: [Record]?
    }

    static func decode(_ bytes: Data, now: Date = .now) throws -> Self {
        let packet = try JSONDecoder().decode(Packet.self, from: bytes)
        let credits = packet.metadata.attributions ?? []
        if packet.metadata.zeroResult == true { return Self(alerts: [], attributions: credits) }
        guard let records = packet.alerts else { throw QWeatherAirError.badResponse }
        let applicable = records.filter { record in
            let start = parseDate(record.effectiveTime) ?? parseDate(record.issuedTime)
            if let start { return start <= now }
            return record.effectiveTime == nil && record.issuedTime == nil
        }
        let removed = Set(applicable.filter { $0.cancels || $0.kind == "update" }.flatMap { $0.messageType?.supersedes ?? [] })
        var seen = Set<String>()
        let active = applicable.compactMap { record -> WeatherAlert? in
            guard !record.cancels, record.urgency?.lowercased() != "past",
                  let title = record.headline, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let expires = parseDate(record.expireTime)
            if let expires { guard expires > now else { return nil } }
            else if record.expireTime != nil { return nil }
            let source = record.senderName ?? ""
            let issued = parseDate(record.issuedTime)
            let id = record.id.flatMap { $0.isEmpty ? nil : $0 } ?? ([title, source, record.issuedTime ?? ""].joined(separator: "|"))
            guard !removed.contains(id), seen.insert(id).inserted else { return nil }
            return WeatherAlert(id: id, title: title, source: source, detail: record.description ?? "",
                                severity: record.color?.code, expiresAt: expires, issuedAt: issued,
                                instruction: record.instruction, eventName: record.eventType?.name)
        }
        return Self(alerts: active, attributions: credits)
    }

    // QWeather sends both minute-precision and second-precision RFC 3339 timestamps.
    private static func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        if let date = formatter.date(from: value) { return date }
        let normalized = value.replacingOccurrences(of: "(T[0-9]{2}:[0-9]{2})(Z|[+-][0-9]{2}:?[0-9]{2})$",
                                                     with: "$1:00$2", options: .regularExpression)
        formatter.formatOptions.remove(.withFractionalSeconds)
        return formatter.date(from: normalized)
    }
}

struct ModuleSnapshot<Value: Codable & Sendable>: Codable, Sendable {
    var value: Value
    var fetchedAt: Date

    func fresh(at now: Date, ttl: TimeInterval) -> Bool {
        let age = now.timeIntervalSince(fetchedAt)
        return age >= 0 && age < ttl
    }
}

actor WeatherModuleCache<Value: Codable & Sendable> {
    private let defaults: UserDefaults
    private let namespace: String
    private let capacity: Int
    private var entries: [String: ModuleSnapshot<Value>]?

    init(_ namespace: String, capacity: Int = 32, suiteName: String? = nil) {
        defaults = suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        self.namespace = namespace
        self.capacity = capacity
    }

    private func current() -> [String: ModuleSnapshot<Value>] {
        if let entries { return entries }
        let disk = defaults.data(forKey: namespace).flatMap {
            try? JSONDecoder().decode([String: ModuleSnapshot<Value>].self, from: $0)
        } ?? [:]
        entries = disk
        return disk
    }

    func read(_ key: String, now: Date = .now, maxAge: TimeInterval = 24 * 3600) -> ModuleSnapshot<Value>? {
        guard let hit = current()[key], hit.fresh(at: now, ttl: maxAge) else { return nil }
        return hit
    }

    func write(_ key: String, value: Value, now: Date = .now) -> ModuleSnapshot<Value> {
        let reading = ModuleSnapshot(value: value, fetchedAt: now)
        var items = current()
        items[key] = reading
        items = Dictionary(uniqueKeysWithValues: items.sorted { $0.value.fetchedAt > $1.value.fetchedAt }
            .prefix(capacity).map { ($0.key, $0.value) })
        entries = items
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: namespace) }
        return reading
    }
}

enum LocalSolar {
    /// NOAA solar equations: unobstructed horizon, zenith 90°50′; this isn't an observed time.
    static func clockTimes(day: String, lat: Double, lon: Double, zone: TimeZone) -> (rise: String, set: String)? {
        guard lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180,
              let noon = DashboardCalendar.solarTime(day: day, clock: "12:00", zone: zone),
              let midnight = DashboardCalendar.solarTime(day: day, clock: "00:00", zone: zone) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        guard let ordinal = cal.ordinality(of: .day, in: .year, for: noon) else { return nil }
        let gamma = 2 * Double.pi * Double(ordinal - 1) / Double(cal.range(of: .day, in: .year, for: noon)?.count ?? 365)
        let equationTime = 229.18 * (0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma)
            - 0.014615 * cos(2 * gamma) - 0.040849 * sin(2 * gamma))
        let decl = 0.006918 - 0.399912 * cos(gamma) + 0.070257 * sin(gamma)
            - 0.006758 * cos(2 * gamma) + 0.000907 * sin(2 * gamma)
            - 0.002697 * cos(3 * gamma) + 0.00148 * sin(3 * gamma)
        let phi = lat * .pi / 180
        let cosHour = cos(90.833 * .pi / 180) / (cos(phi) * cos(decl)) - tan(phi) * tan(decl)
        guard (-1...1).contains(cosHour) else { return nil }
        let hour = acos(cosHour) * 180 / .pi
        let localNoon = 720 - 4 * lon - equationTime + Double(zone.secondsFromGMT(for: noon)) / 60
        let rise = midnight.addingTimeInterval(((localNoon - hour * 4) * 60).rounded())
        let set = midnight.addingTimeInterval(((localNoon + hour * 4) * 60).rounded())
        return (DashboardCalendar.clock(rise, zone: zone), DashboardCalendar.clock(set, zone: zone))
    }
}
