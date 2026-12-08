import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum RegularWeatherProvider: String, CaseIterable, Codable, Sendable {
    case china, openMeteo

    var name: String { self == .china ? "华风爱科 · 中国天气通" : "Open-Meteo" }
    var website: URL { URL(string: self == .china ? "https://platform.weathercn.com/" : "https://open-meteo.com/")! }
    var needsKey: Bool { self == .china }

    func apiKey(_ chinaKey: String) -> String { needsKey ? chinaKey : "" }
    func cacheFields(cityID: String, chinaKey: String) -> [String] { [rawValue, cityID, apiKey(chinaKey)] }
}

enum QWeatherAttribution {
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
        guard let pair = Self.coordinates(lat: lat, lon: lon) else { return nil }
        var url = URLComponents()
        url.scheme = "https"; url.host = host; url.path = "/airquality/v1/current/" + pair
        // QWeather uses the explicit language code zh for Simplified Chinese.
        url.queryItems = [URLQueryItem(name: "lang", value: "zh")]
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
    case location, denied, quota, badResponse, unavailableCN
    var errorDescription: String? {
        switch self {
        case .location: return "和风天气无法使用此地的坐标。"
        case .denied: return "和风天气未授权，请检查 API Host、Key 和空气质量权限。"
        case .quota: return "和风天气请求额度已用完，请稍后再试。"
        case .badResponse: return "和风天气暂不可用，请稍后再试。"
        case .unavailableCN: return "和风天气没有返回该地区的中国 AQI。"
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
        guard let request = config.request(lat: lat, lon: lon) else { throw QWeatherAirError.location }
        do {
            let (bytes, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw QWeatherAirError.badResponse }
            switch http.statusCode {
            case 200: break
            case 401, 403: throw QWeatherAirError.denied
            case 429: throw QWeatherAirError.quota
            default: throw QWeatherAirError.badResponse
            }
            guard bytes.count < 500_000 else { throw QWeatherAirError.badResponse }
            let packet = try JSONDecoder().decode(Packet.self, from: bytes)
            return try parse(packet)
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
