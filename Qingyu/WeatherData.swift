import Foundation
import CoreFoundation
import Security
import CryptoKit

struct City: Identifiable, Codable, Equatable, Sendable {
    var name: String
    var region: String
    var lat: Double
    var lon: Double
    var locationKey: String? = nil
    var id: String { "\(name)|\(region)|\(lat)|\(lon)" }
}

struct WeatherNow: Codable, Sendable {
    var temp: Int
    var feels: Int?
    var humidity: Int?
    var wind: Int?
    var text: String
    var icon: String
    var updated: String
}

struct WeatherDay: Identifiable, Codable, Sendable {
    var date: String
    var low: Int
    var high: Int
    var text: String
    var icon: String
    var rain: Int?
    var id: String { date }
}

struct Forecast: Codable, Sendable {
    var current: WeatherNow
    var days: [WeatherDay]
    var source: String
    var locationKey: String? = nil
    var metrics = WeatherMetrics()
    var attributions: [String]? = nil
}


enum WeatherKey {
    private static func query(_ account: String) -> [String: Any] { [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: Bundle.main.bundleIdentifier ?? "com.dreamjiaozi.weather",
        kSecAttrAccount as String: account
    ] }
    static func read(account: String = "weathercn-api-key") -> String {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func save(_ value: String, account: String = "weathercn-api-key") -> Bool {
        let query = query(account)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard (4...(account == "weathercn-api-key" ? 256 : 4096)).contains(trimmed.count), !trimmed.contains(where: \.isWhitespace) else { return false }
        let data = Data(trimmed.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status != errSecItemNotFound { return status == errSecSuccess }
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }
}

private typealias JSON = [String: Any]
private struct WeatherFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum OpenMeteoFailure: LocalizedError {
    case unsupportedFields, invalidPayload, rejected, quota, connection, dns, offline, tls, timedOut, connectionLost, unavailable(Int)
    var errorDescription: String? {
        switch self {
        case .unsupportedFields: return "Open-Meteo 不支持此地的预报参数。"
        case .invalidPayload: return "Open-Meteo 没有返回有效预报。"
        case .rejected: return "Open-Meteo 拒绝了请求，不是华风爱科 Key 的问题。"
        case .quota: return "Open-Meteo 暂时限流，请稍后再试。"
        case .connection: return "暂时连不上 Open-Meteo，请确认能访问后重试。"
        case .dns: return "找不到 Open-Meteo 的服务器地址，可用浏览器测试网络。"
        case .offline: return "系统没有为晴屿天气提供可用网络，请检查 Wi-Fi 或蜂窝数据权限。"
        case .tls: return "与 Open-Meteo 的安全连接失败，请检查系统时间或网络。"
        case .timedOut: return "Open-Meteo 请求超时，可用浏览器测试网络。"
        case .connectionLost: return "连接 Open-Meteo 时网络中断，请稍后重试。"
        case .unavailable(let code): return "Open-Meteo 暂不可用（HTTP \(code)）。"
        }
    }
    var canUseReducedRequest: Bool {
        switch self {
        case .unsupportedFields, .invalidPayload, .timedOut, .connectionLost: return true
        default: return false
        }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

private extension Dictionary where Key == String, Value == Any {
    func object(_ k: String) -> JSON? { self[k] as? JSON }
    func objects(_ k: String) -> [JSON] { self[k] as? [JSON] ?? [] }
    func string(_ k: String) -> String { self[k] as? String ?? (self[k] as? NSNumber)?.stringValue ?? "" }
    func number(_ k: String) -> Int? { weatherInt(self[k]) }
    func coordinate(_ k: String) -> Double? { (self[k] as? NSNumber)?.doubleValue ?? Double(string(k)) }
    func metric(_ k: String) -> Int? { object(k)?.object("Metric")?.number("Value") }
    var localSource: JSON? {
        guard let s = object("LocalSource"), (s.number("Id") ?? s.number("id") ?? s.number("ID")) == 7 else { return nil }
        return s
    }
}

private func weatherInt(_ value: Any?) -> Int? {
    let number = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap { Double($0) }
    guard let number, number.isFinite, abs(number) < 1_000_000 else { return nil }
    return Int(number.rounded())
}
private func observationTime(_ text: String) -> String { String(text.replacingOccurrences(of: "T", with: " ").prefix(16)) }

enum WeatherAPI {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 12
        c.timeoutIntervalForResource = 18
        c.urlCache = nil
        c.httpCookieStorage = nil
        return URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
    }()
    private static let local: [(City, String)] = [
        (City(name: "西宁", region: "青海", lat: 36.62, lon: 101.78), "xining"),
        (City(name: "咸阳", region: "陕西", lat: 34.33, lon: 108.71), "xianyang"),
        (City(name: "西安", region: "陕西", lat: 34.26, lon: 108.94), "xian"),
        (City(name: "兰州", region: "甘肃", lat: 36.06, lon: 103.83), "lanzhou"),
        (City(name: "北京", region: "北京", lat: 39.90, lon: 116.41), "beijing"),
        (City(name: "上海", region: "上海", lat: 31.23, lon: 121.47), "shanghai"),
        (City(name: "广州", region: "广东", lat: 23.13, lon: 113.26), "guangzhou"),
        (City(name: "深圳", region: "广东", lat: 22.54, lon: 114.06), "shenzhen"),
        (City(name: "成都", region: "四川", lat: 30.66, lon: 104.07), "chengdu"),
        (City(name: "重庆", region: "重庆", lat: 29.56, lon: 106.55), "chongqing"),
        (City(name: "杭州", region: "浙江", lat: 30.27, lon: 120.15), "hangzhou"),
        (City(name: "南京", region: "江苏", lat: 32.06, lon: 118.80), "nanjing"),
        (City(name: "武汉", region: "湖北", lat: 30.59, lon: 114.30), "wuhan"),
        (City(name: "长沙", region: "湖南", lat: 28.23, lon: 112.94), "changsha"),
        (City(name: "郑州", region: "河南", lat: 34.75, lon: 113.62), "zhengzhou"),
        (City(name: "济南", region: "山东", lat: 36.65, lon: 117.12), "jinan"),
        (City(name: "青岛", region: "山东", lat: 36.07, lon: 120.38), "qingdao"),
        (City(name: "天津", region: "天津", lat: 39.08, lon: 117.20), "tianjin"),
        (City(name: "沈阳", region: "辽宁", lat: 41.81, lon: 123.43), "shenyang"),
        (City(name: "哈尔滨", region: "黑龙江", lat: 45.80, lon: 126.53), "harbin"),
        (City(name: "长春", region: "吉林", lat: 43.82, lon: 125.32), "changchun"),
        (City(name: "石家庄", region: "河北", lat: 38.04, lon: 114.51), "shijiazhuang"),
        (City(name: "太原", region: "山西", lat: 37.87, lon: 112.55), "taiyuan"),
        (City(name: "呼和浩特", region: "内蒙古", lat: 40.84, lon: 111.75), "hohhot"),
        (City(name: "银川", region: "宁夏", lat: 38.49, lon: 106.23), "yinchuan"),
        (City(name: "乌鲁木齐", region: "新疆", lat: 43.83, lon: 87.62), "urumqi"),
        (City(name: "拉萨", region: "西藏", lat: 29.65, lon: 91.14), "lhasa"),
        (City(name: "昆明", region: "云南", lat: 25.04, lon: 102.71), "kunming"),
        (City(name: "贵阳", region: "贵州", lat: 26.65, lon: 106.63), "guiyang"),
        (City(name: "南宁", region: "广西", lat: 22.82, lon: 108.37), "nanning"),
        (City(name: "海口", region: "海南", lat: 20.04, lon: 110.33), "haikou"),
        (City(name: "福州", region: "福建", lat: 26.08, lon: 119.30), "fuzhou"),
        (City(name: "厦门", region: "福建", lat: 24.48, lon: 118.09), "xiamen"),
        (City(name: "南昌", region: "江西", lat: 28.68, lon: 115.86), "nanchang"),
        (City(name: "合肥", region: "安徽", lat: 31.82, lon: 117.23), "hefei"),
        (City(name: "苏州", region: "江苏", lat: 31.30, lon: 120.59), "suzhou"),
        (City(name: "宁波", region: "浙江", lat: 29.87, lon: 121.55), "ningbo"),
        (City(name: "大连", region: "辽宁", lat: 38.91, lon: 121.61), "dalian"),
        (City(name: "格尔木", region: "青海", lat: 36.40, lon: 94.90), "golmud"),
        (City(name: "海东", region: "青海", lat: 36.50, lon: 102.10), "haidong"),
    ]
    static var cities: [City] { local.map { $0.0 } }

    static func searchMainApp(_ query: String, key: String) async throws -> [City] {
        if !key.isEmpty { return try await search(query, key: key) }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return Array(cities.prefix(10)) }
        return local.filter { $0.0.name.contains(term) || $0.0.region.contains(term) || $0.1.contains(term.lowercased()) }
            .map { $0.0 }
    }
    static func search(_ query: String, key: String) async throws -> [City] {
        let k = try validated(key)
        let term = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !term.isEmpty else { return Array(cities.prefix(10)) }
        let bare = term.hasSuffix("市") ? String(term.dropLast()) : term
        let normalized = term.lowercased().filter { $0.isLetter || $0.isNumber }
        let nearby = local.filter { (!bare.isEmpty && $0.0.name.contains(bare)) || (!normalized.isEmpty && $0.1.contains(normalized)) }.map { $0.0 }
        guard term.count >= 2 else { return nearby }
        do {
            let remote: [City]
            if k.isEmpty {
                let doc = try await fetch("geocoding-api.open-meteo.com", "/v1/search", ["name":term,"count":"15","language":"zh","countryCode":"CN"]) as? JSON
                remote = (doc?.objects("results") ?? []).compactMap { v -> City? in
                    guard v.string("country_code") == "CN", !v.string("name").isEmpty, let lat=v.coordinate("latitude"), let lon=v.coordinate("longitude"), abs(lat)<=90, abs(lon)<=180 else { return nil }
                    return City(name:v.string("name"),region:v.string("admin1"),lat:lat,lon:lon)
                }
            } else {
                let result = try await china("/locations/v1/cities/translate", k, ["q":term,"details":"false"])
                remote = (result as? [JSON] ?? []).compactMap(decodeChinaCity)
            }
            var used = Set<String>()
            return Array((remote + nearby).filter { c in
                let name = c.name.hasSuffix("市") ? String(c.name.dropLast()) : c.name
                return used.insert("\(name)|\((c.lat * 10).rounded())|\((c.lon * 10).rounded())").inserted
            }.prefix(16))
        } catch {
            try Task.checkCancellation()
            if nearby.isEmpty { throw error }
            return nearby
        }
    }
    typealias OpenForecastRequest = @Sendable ([String: String]) async throws -> Any

    // Both the home loader and the hourly sheet must pass the actual chosen provider.
    static func loadRegular(_ city: City, provider: RegularWeatherProvider, chinaKey: String,
                            request: OpenForecastRequest? = nil) async throws -> Forecast {
        guard abs(city.lat) <= 90, abs(city.lon) <= 180 else { throw WeatherFailure("城市坐标无效，请重新选择。") }
        switch provider {
        case .china:
            let k = try validated(chinaKey)
            guard !k.isEmpty else { throw WeatherFailure("请先配置华风爱科 OpenAPI Key。") }
            return try await loadChina(city, k, extended: true)
        case .openMeteo:
            return try await loadOpenForecast(city, days: "10", request: request)
        case .qWeather:
            throw WeatherFailure("请先配置和风天气 API Host 和 Key。")
        }
    }

    static func loadRegularHourly(_ city: City, provider: RegularWeatherProvider, chinaKey: String,
                                  request: OpenForecastRequest? = nil) async throws -> HourlyWeatherReport {
        guard abs(city.lat) <= 90, abs(city.lon) <= 180 else { throw WeatherFailure("城市坐标无效，请重新选择。") }
        switch provider {
        case .china:
            let k = try validated(chinaKey)
            guard !k.isEmpty else { throw WeatherFailure("请先配置华风爱科 OpenAPI Key。") }
            return try await loadHourly(city, key: k)
        case .openMeteo:
            return try await loadOpenHourly(city, request: request)
        case .qWeather:
            throw WeatherFailure("请先配置和风天气 API Host 和 Key。")
        }
    }

    static func load(_ city: City, key: String, extended: Bool = false) async throws -> Forecast {
        let k = try validated(key)
        guard abs(city.lat)<=90, abs(city.lon)<=180 else { throw WeatherFailure("城市坐标无效，请重新选择。") }
        if !k.isEmpty { return try await loadChina(city, k, extended: extended) }
        return try await loadOpenForecast(city, days: extended ? "10" : "7", request: nil)
    }

    private static func publicOpenForecast(_ query: [String: String]) async throws -> Any {
        try await fetch("api.open-meteo.com", "/v1/forecast", query)
    }

    private static func loadOpenForecast(_ city: City, days: String, request: OpenForecastRequest?) async throws -> Forecast {
        let fetchOpen = request ?? { query in try await publicOpenForecast(query) }
        var query = ["latitude": String(city.lat), "longitude": String(city.lon), "timezone": "Asia/Shanghai",
                     "forecast_days": days, "current": MetricsDecoder.openCurrent, "daily": MetricsDecoder.openDaily]
        var partial: Forecast?
        do {
            let data = try await fetchOpen(query)
            let forecast = try decodeOpenForecast(data)
            if !forecast.days.isEmpty { return forecast }
            partial = forecast
        } catch let e as OpenMeteoFailure where e.canUseReducedRequest {
            try Task.checkCancellation()
        }
        query["current"] = "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day,wind_speed_10m"
        query["daily"] = "weather_code,temperature_2m_min,temperature_2m_max,precipitation_probability_max"
        do {
            let compact = try decodeOpenForecast(try await fetchOpen(query))
            return compact.days.isEmpty ? partial ?? compact : compact
        } catch {
            try Task.checkCancellation()
            if let partial { return partial }
            throw error
        }
    }

    private static func decodeOpenForecast(_ data: Any) throws -> Forecast {
        guard let doc = data as? JSON, let n = doc.object("current"), let temp = n.number("temperature_2m") else {
            throw OpenMeteoFailure.invalidPayload
        }
        let d = doc.object("daily") ?? [:]
        let label = wmo(n.number("weather_code") ?? -1, night: n.number("is_day") == 0)
        let current = WeatherNow(temp: temp, feels: n.number("apparent_temperature"), humidity: n.number("relative_humidity_2m"),
                                 wind: n.number("wind_speed_10m"), text: label.0, icon: label.1, updated: observationTime(n.string("time")))
        let dates = d["time"] as? [String] ?? []
        let lows = d["temperature_2m_min"] as? [Any] ?? [], highs = d["temperature_2m_max"] as? [Any] ?? []
        let codes = d["weather_code"] as? [Any] ?? [], rain = d["precipitation_probability_max"] as? [Any] ?? []
        let days = dates.indices.compactMap { i -> WeatherDay? in
            guard lows.indices.contains(i), highs.indices.contains(i), let low = weatherInt(lows[i]), let high = weatherInt(highs[i]), low <= high else { return nil }
            let label = wmo(codes.indices.contains(i) ? weatherInt(codes[i]) ?? -1 : -1)
            return WeatherDay(date: dates[i], low: low, high: high, text: label.0, icon: label.1,
                              rain: rain.indices.contains(i) ? weatherInt(rain[i]) : nil)
        }
        return Forecast(current: current, days: days, source: "Open-Meteo", metrics: MetricsDecoder.openMeteo(current: n, daily: d))
    }
    private static func validated(_ key:String) throws -> String {
        let k=key.trimmingCharacters(in:.whitespacesAndNewlines)
        guard k.isEmpty || ((4...256).contains(k.count) && !k.contains(where: \.isWhitespace)) else { throw WeatherFailure("请检查华风爱科 OpenAPI Key。") }
        return k
    }
    private static func fetch(_ host: String, _ path: String, _ params: [String:String]) async throws -> Any {
        guard ["api.open-meteo.com","archive-api.open-meteo.com","geocoding-api.open-meteo.com","openapi.weathercn.com"].contains(host) else { throw WeatherFailure("不支持此数据服务。") }
        var c=URLComponents(); c.scheme="https"; c.host=host; c.path=path
        c.queryItems=params.keys.sorted().map { URLQueryItem(name:$0,value:params[$0]) }
        c.percentEncodedQuery=c.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        guard let url=c.url else { throw WeatherFailure("无法构建天气请求。") }
        var req=URLRequest(url:url,cachePolicy:.useProtocolCachePolicy,timeoutInterval:12)
        req.setValue("application/json",forHTTPHeaderField:"Accept")
        do {
            let (data,response)=try await session.data(for:req)
            guard let http=response as? HTTPURLResponse else { throw WeatherFailure("天气服务响应无效。") }
            if host.hasSuffix(".open-meteo.com") {
                switch http.statusCode {
                case 200..<300:
                    guard let json = try? JSONSerialization.jsonObject(with: data) else { throw OpenMeteoFailure.invalidPayload }
                    return json
                case 400, 422: throw OpenMeteoFailure.unsupportedFields
                case 401, 403: throw OpenMeteoFailure.rejected
                case 429: throw OpenMeteoFailure.quota
                default: throw OpenMeteoFailure.unavailable(http.statusCode)
                }
            }
            switch http.statusCode {
            case 200..<300: return try JSONSerialization.jsonObject(with:data)
            case 401,403: throw WeatherFailure("天气服务未授权，请检查华风爱科密钥和接口权限。")
            case 429: throw WeatherFailure("请求过多或额度已用完，请稍后重试。")
            default: throw WeatherFailure("天气服务暂不可用（HTTP \(http.statusCode)）。")
            }
        } catch let e as WeatherFailure { throw e }
        catch let e as OpenMeteoFailure { throw e }
        catch {
            try Task.checkCancellation()
            if host.hasSuffix(".open-meteo.com") {
                switch (error as? URLError)?.code {
                case .cannotFindHost, .dnsLookupFailed: throw OpenMeteoFailure.dns
                case .notConnectedToInternet, .dataNotAllowed: throw OpenMeteoFailure.offline
                case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                     .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid: throw OpenMeteoFailure.tls
                case .timedOut: throw OpenMeteoFailure.timedOut
                case .networkConnectionLost: throw OpenMeteoFailure.connectionLost
                default: throw OpenMeteoFailure.connection
                }
            }
            throw WeatherFailure("天气服务连接或数据读取失败，请稍后重试。")
        }
    }
    private static func china(_ path:String, _ key:String, _ parameters:[String:String] = [:]) async throws -> Any {
        var q=parameters; q["apikey"]=key; q["language"]="zh-cn"
        return try await fetch("openapi.weathercn.com",path,q)
    }
    private static func keyIsSafe(_ id: String) -> Bool { id.range(of:"^[A-Za-z0-9_-]{1,64}$",options:.regularExpression) != nil }
    private static func decodeChinaCity(_ v: JSON) -> City? {
        guard let position=v.object("GeoPosition"), let lat=position.coordinate("Latitude"), let lon=position.coordinate("Longitude"), abs(lat)<=90, abs(lon)<=180 else { return nil }
        let id=v.string("Key"), a=v.string("LocalizedName"), name=a.isEmpty ? v.string("EnglishName") : a, country=v.object("Country")?.string("ID") ?? ""
        guard keyIsSafe(id), !name.isEmpty, country.isEmpty || country == "CN" else { return nil }
        return City(name:name,region:v.object("AdministrativeArea")?.string("LocalizedName") ?? "",lat:lat,lon:lon,locationKey:id)
    }
    static func chinaLocationID(_ city: City, key: String) async throws -> String {
        var id=city.locationKey ?? ""
        if !keyIsSafe(id) {
            let coords=String(format:"%.3f,%.3f",locale:Locale(identifier:"en_US_POSIX"),city.lat,city.lon)
            let value=try await china("/locations/v1/cities/geoposition/search.json",key,["q":coords])
            id=(value as? JSON).flatMap(decodeChinaCity)?.locationKey ?? ""
        }
        guard keyIsSafe(id) else { throw WeatherFailure("华风爱科无法识别该城市，请重新搜索。") }
        return id
    }
    private static func loadChina(_ city: City, _ key: String, extended: Bool) async throws -> Forecast {
        let id = try await chinaLocationID(city, key: key)
        let locationID = id
        async let nowValue = china("/currentconditions/v1/\(locationID).json", key, ["details":"true"])
        let options = ["details":"true", "metric":"true"]
        var daily: JSON?
        if extended {
            let preferred = try? await china("/forecasts/v1/daily/10day/\(locationID).json", key, options) as? JSON
            try Task.checkCancellation()
            if let preferred, !decodeChinaDays(preferred).isEmpty { daily = preferred }
        }
        if daily == nil {
            daily = try await china("/forecasts/v1/daily/5day/\(locationID).json", key, options) as? JSON
        }
        let observations = try await nowValue
        guard let n = (observations as? [JSON])?.first, let d = daily else {
            throw WeatherFailure("华风爱科没有返回有效天气数据。")
        }
        let src=n.localSource
        guard let temp=src?.number("Temperature") ?? n.metric("Temperature") else { throw WeatherFailure("华风爱科缺少温度数据。") }
        let isDay=(n["IsDayTime"] as? Bool) ?? true
        let local=localCondition(src,day:isDay)
        let label=n.string("WeatherText")
        let current=WeatherNow(temp:temp,feels:n.metric("RealFeelTemperature"),humidity:n.number("RelativeHumidity"),wind:n.object("Wind")?.metric("Speed"),text:local?.0 ?? (label.isEmpty ? "未知" : label),icon:local?.1 ?? chinaIcon(n.number("WeatherIcon") ?? -1,day:isDay),updated:observationTime(n.string("LocalObservationDateTime")))
        let raw=d.objects("DailyForecasts")
        let days = decodeChinaDays(d)
        guard !days.isEmpty else { throw WeatherFailure("华风爱科没有返回有效的逐日预报。") }
        var names=["华风爱科 · 中国天气通"]
        var credits=[src?.string("PubName") ?? ""]
        for item in raw {
            credits.append(item.object("Day")?.localSource?.string("PubName") ?? "")
            credits.append(contentsOf:item["Sources"] as? [String] ?? [])
        }
        for rawName in credits where names.count < 4 {
            let name=rawName.trimmingCharacters(in:.whitespacesAndNewlines)
            if !name.isEmpty && !names.contains(name) && name != "华风爱科" && name != "中国天气通" { names.append(name) }
        }
        return Forecast(current:current,days:days,source:names.joined(separator:" · "),locationKey:id,
                        metrics:MetricsDecoder.weatherCN(current:n,daily:d))
    }
    private static func decodeChinaDays(_ document: JSON) -> [WeatherDay] {
        let raw = document.objects("DailyForecasts")
        return raw.compactMap { item -> WeatherDay? in
            guard let t=item.object("Temperature"), let low=t.object("Minimum")?.number("Value"), let high=t.object("Maximum")?.number("Value") else { return nil }
            let date=String(item.string("Date").prefix(10)); guard !date.isEmpty else { return nil }
            let day=item.object("Day") ?? [:], night=item.object("Night")
            let lc=localCondition(day.localSource,day:true), txt=day.string("IconPhrase")
            let chance=[day.number("PrecipitationProbability"),night?.number("PrecipitationProbability")].compactMap { $0 }.max()
            return WeatherDay(date:date,low:low,high:high,text:lc?.0 ?? (txt.isEmpty ? "未知" : txt),icon:lc?.1 ?? chinaIcon(day.number("Icon") ?? -1),rain:chance)
        }
    }

    static func loadAirQualityCN(_ id: String, key: String) async throws -> AirQualityCN? {
        guard keyIsSafe(id), !key.isEmpty else { return nil }
        let raw = try await china("/airquality/v1/global/observations/\(id).json", key)
        return MetricsDecoder.aqCN(raw)
    }
    static func loadHistoricalHighs(_ city: City, lastYear: Int) async throws -> HistoricalHighs {
        let firstYear = lastYear - 4
        let raw = try await fetch("archive-api.open-meteo.com", "/v1/archive", [
            "latitude": String(city.lat), "longitude": String(city.lon), "timezone": "Asia/Shanghai",
            "start_date": "\(firstYear)-01-01", "end_date": "\(lastYear)-12-31",
            "daily": "temperature_2m_max", "models": "era5_land", "temperature_unit": "celsius"
        ])
        guard let daily = (raw as? JSON)?.object("daily"), let dates = daily["time"] as? [String],
              let entries = daily["temperature_2m_max"] as? [Any],
              let result = HistoricalHighs.decode(dates: dates, values: entries.map { ($0 as? NSNumber)?.doubleValue },
                                                   firstYear: firstYear, lastYear: lastYear) else {
            throw OpenMeteoFailure.invalidPayload
        }
        return result
    }

    static func loadOpenMetrics(_ city: City, days: Int = 5) async throws -> WeatherMetrics? {
        let doc = try await fetch("api.open-meteo.com", "/v1/forecast", [
            "latitude":String(city.lat),"longitude":String(city.lon),"timezone":"Asia/Shanghai","forecast_days":String(min(max(days, 1), 10)),
            "current":MetricsDecoder.openCurrent, "daily":MetricsDecoder.openDaily
        ])
        guard let value = doc as? JSON, let n = value.object("current"), let d = value.object("daily") else { return nil }
        return MetricsDecoder.openMeteo(current:n,daily:d)
    }
    static func loadAlerts(_ id: String, key: String) async throws -> [WeatherAlert] {
        guard keyIsSafe(id), !key.isEmpty else { return [] }
        let raw = try await china("/alerts/v1/\(id).json", key, ["details": "true"])
        guard let list = raw as? [JSON] else { throw WeatherFailure("预警服务返回的数据无效。") }
        let now = Date().timeIntervalSince1970
        var seen: Set<String> = []
        return list.compactMap { entry in
            let id = entry.string("AlertID")
            let title = entry.object("Description")?.string("Localized") ?? ""
            guard !id.isEmpty, !title.isEmpty else { return nil }
            let areas = entry.objects("Area")
            let active = areas.filter { area in
                let start = area.coordinate("EpochStartTime") ?? 0
                let end = area.coordinate("EpochEndTime") ?? .infinity
                let action = area.object("LastAction")
                return start <= now && (end <= 0 || end > now)
                    && !(action?.string("English").lowercased().contains("cancel") ?? false)
                    && !(action?.string("Localized").contains("解除") ?? false)
            }
            guard (areas.isEmpty || !active.isEmpty), seen.insert(id).inserted else { return nil }
            let source = entry.string("Source")
            let detail = (active.first?.string("Text") ?? "")
            let levels = [entry.object("Color")?.string("Name"), entry.string("AlarmLevel"), entry.string("Level")]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            let red = ["red", "红", "红色", "红色预警"]
            let orange = ["orange", "橙", "橙色", "橙色预警"]
            let severity = levels.first { red.contains($0.lowercased()) }
                ?? levels.first { orange.contains($0.lowercased()) }
                ?? levels.first { ["yellow", "blue", "黄", "黄色", "黄色预警", "蓝", "蓝色", "蓝色预警"].contains($0.lowercased()) }
            let expiresAt = active.compactMap { $0.coordinate("EpochEndTime") }
                .filter { $0.isFinite && $0 > now }.max().map { Date(timeIntervalSince1970: $0) }
            return WeatherAlert(id: id, title: title, source: source, detail: [detail, source].filter { !$0.isEmpty }.joined(separator: "\n"),
                                severity: severity, expiresAt: expiresAt)
        }
    }

    private static func localCondition(_ src:JSON?, day:Bool) -> (String,String)? {
        guard let code=src?.number("WeatherCode") else { return nil }
        let names=["晴","多云","阴","阵雨","雷阵雨","雷阵雨伴有冰雹","雨夹雪","小雨","中雨","大雨","暴雨","大暴雨","特大暴雨","阵雪","小雪","中雪","大雪","暴雪","雾","冻雨","沙尘暴","小到中雨","中到大雨","大到暴雨","暴雨到大暴雨","大暴雨到特大暴雨","小到中雪","中到大雪","大到暴雪","浮尘","扬沙","强沙尘暴","浓雾","龙卷风"]
        let extra=[49:"强浓雾",53:"霾",54:"中度霾",55:"重度霾",56:"严重霾",57:"大雾",58:"特强浓雾",301:"雨",302:"雪"]
        guard let name=(names.indices.contains(code) ? names[code] : extra[code]) else { return nil }
        let symbol:String
        switch code {
        case 0: symbol=day ? "sun" : "night"
        case 4,5,33: symbol="storm"
        case 3,7...12,19,21...25,301: symbol="rain"
        case 6,13...17,26...28,302: symbol="snow"
        case 18,20,29...32,49,53...58: symbol="fog"
        default: symbol="cloud"
        }
        return (name,symbol)
    }
    private static func chinaIcon(_ code:Int,day:Bool=true)->String {
        switch code {
        case 1,2,30: return day ? "sun" : "night"
        case 33,34: return "night"
        case 11: return "fog"
        case 15,16,17,41,42: return "storm"
        case 12,13,14,18,24,25,26,29,39,40: return "rain"
        case 19,20,21,22,23,43,44: return "snow"
        default: return "cloud"
        }
    }
    private static func wmo(_ c:Int,night:Bool=false)->(String,String) {
        switch c {
        case 0: return ("晴",night ? "night" : "sun")
        case 1: return ("大部晴朗",night ? "night" : "sun")
        case 2: return ("多云","cloud")
        case 3: return ("阴","cloud")
        case 45,48: return ("雾","fog")
        case 51,53,55: return ("毛毛雨","rain")
        case 56,57,66,67: return ("冻雨","rain")
        case 61,80: return ("小雨","rain")
        case 63,81: return ("中雨","rain")
        case 65,82: return ("大雨","rain")
        case 71,73,75,77,85,86: return ("降雪","snow")
        case 95,96,99: return ("雷暴","storm")
        default: return ("未知","cloud")
        }
    }
}


/// A grant stored in the widget configuration is ciphertext, not the provider
/// credential. The widget's decrypting key never leaves its own local keychain.
enum WidgetCredentialLink {
    private static let tag = Data("com.dreamjiaozi.qingyu.widget-credential.v1".utf8)
    private static let header = "QYW1."
    private static let identity: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.dreamjiaozi.qingyu.widget-pair-key",
        kSecAttrAccount as String: "curve25519-private-key-v1",
        kSecAttrSynchronizable as String: false
    ]
    enum LinkError: Error { case invalid, keychainUnavailable }

    typealias PrivateKey = Curve25519.KeyAgreement.PrivateKey
    typealias PublicKey = Curve25519.KeyAgreement.PublicKey

    static func encode(_ bytes: Data) -> String {
        bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ string: String) -> Data? {
        guard string.utf8.count <= 750,
              !string.isEmpty,
              string.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
              string.count % 4 != 1 else { return nil }
        let base = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: base + String(repeating: "=", count: (4 - base.count % 4) % 4))
    }

    static func recipient(from string: String) -> PublicKey? {
        guard let data = decode(string), data.count == 32 else { return nil }
        return try? PublicKey(rawRepresentation: data)
    }

    static func fingerprint(_ recipient: PublicKey) -> String {
        SHA256.hash(data: recipient.rawRepresentation).prefix(3).map { String(format: "%02X", $0) }.joined()
    }

    private static func symmetricKey(_ ours: PrivateKey, _ theirs: PublicKey, sender: PublicKey, recipient: PublicKey) throws -> SymmetricKey {
        let secret = try ours.sharedSecretFromKeyAgreement(with: theirs)
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: tag,
            sharedInfo: sender.rawRepresentation + recipient.rawRepresentation, outputByteCount: 32)
    }

    private static func validated(_ value: String) -> String? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return (4...256).contains(value.utf8.count) && !value.contains(where: \.isWhitespace) ? value : nil
    }

    static func seal(_ credential: String, to recipient: PublicKey) throws -> String {
        guard let credential = validated(credential) else { throw LinkError.invalid }
        let sender = PrivateKey()
        let key = try symmetricKey(sender, recipient, sender: sender.publicKey, recipient: recipient)
        let box = try AES.GCM.seal(Data(credential.utf8), using: key, authenticating: tag)
        guard let ciphertext = box.combined else { throw LinkError.invalid }
        return header + encode(sender.publicKey.rawRepresentation + ciphertext)
    }

    static func open(_ code: String, for recipient: PrivateKey) throws -> String {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.hasPrefix(header), let payload = decode(String(code.dropFirst(header.count))),
              (64...316).contains(payload.count) else { throw LinkError.invalid }
        let sender = try PublicKey(rawRepresentation: Data(payload.prefix(32)))
        let key = try symmetricKey(recipient, sender, sender: sender, recipient: recipient.publicKey)
        let box = try AES.GCM.SealedBox(combined: Data(payload.dropFirst(32)))
        let plaintext = try AES.GCM.open(box, using: key, authenticating: tag)
        guard let value = String(data: plaintext, encoding: .utf8), let credential = validated(value) else { throw LinkError.invalid }
        return credential
    }

    /// Call only from the widget extension; the containing app sees just the
    /// public key via an explicit widget tap.
    static func widgetPrivateKey() throws -> PrivateKey {
        func existing() -> (OSStatus, Data?) {
            var query = identity
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            return (status, result as? Data)
        }
        let (status, stored) = existing()
        if status == errSecSuccess, let bytes = stored { return try PrivateKey(rawRepresentation: bytes) }
        guard status == errSecItemNotFound else { throw LinkError.keychainUnavailable }
        let created = PrivateKey()
        var query = identity
        query[kSecValueData as String] = created.rawRepresentation
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        switch SecItemAdd(query as CFDictionary, nil) {
        case errSecSuccess: return created
        case errSecDuplicateItem:
            guard let bytes = existing().1 else { throw LinkError.keychainUnavailable }
            return try PrivateKey(rawRepresentation: bytes)
        default: throw LinkError.keychainUnavailable
        }
    }
}

/// A provider forecast point, not a past observation or a daily statistic.
struct HourlyWeatherPoint: Identifiable, Codable, Sendable {
    let time: Date
    let temperature: Double
    let feelsLike: Double?
    let precipitation: Int?
    let condition: String
    let icon: String
    var id: Date { time }
}

struct HourlyWeatherReport: Codable, Sendable {
    let points: [HourlyWeatherPoint]
    let timeZone: TimeZone
    let source: String
    var attributions: [String]? = nil
}

extension WeatherAPI {
    static func loadHourly(_ city: City, key: String) async throws -> HourlyWeatherReport {
        let serviceKey = try validated(key)
        guard abs(city.lat) <= 90, abs(city.lon) <= 180 else { throw WeatherFailure("城市坐标无效，请重新选择。") }
        if serviceKey.isEmpty { return try await loadOpenHourly(city, request: nil) }
        var id = city.locationKey ?? ""
        if !keyIsSafe(id) {
            let coords = String(format: "%.3f,%.3f", locale: Locale(identifier: "en_US_POSIX"), city.lat, city.lon)
            let raw = try await china("/locations/v1/cities/geoposition/search.json", serviceKey, ["q": coords])
            id = (raw as? JSON).flatMap(decodeChinaCity)?.locationKey ?? ""
        }
        guard keyIsSafe(id) else { throw WeatherFailure("华风爱科无法识别该城市，请重新搜索。") }
        let data = try await china("/forecasts/v1/hourly/24hour/\(id).json", serviceKey, ["details": "true", "metric": "true"])
        return try decodeChinaHourly(data)
    }

    private static func loadOpenHourly(_ city: City, request: OpenForecastRequest?) async throws -> HourlyWeatherReport {
        let fetchOpen = request ?? { query in try await publicOpenForecast(query) }
        var query = ["latitude": String(city.lat), "longitude": String(city.lon), "timezone": "auto",
                     "timeformat": "unixtime", "forecast_hours": "25",
                     "hourly": "temperature_2m,apparent_temperature,precipitation_probability,weather_code,is_day"]
        do {
            return try decodeOpenHourly(try await fetchOpen(query))
        } catch let e as OpenMeteoFailure where e.canUseReducedRequest {
            try Task.checkCancellation()
            query["hourly"] = "temperature_2m,weather_code,is_day"
            return try decodeOpenHourly(try await fetchOpen(query))
        }
    }

    // Keep decoders separately testable without live API keys.
    static func decodeOpenHourly(_ data: Any, now: Date = .now) throws -> HourlyWeatherReport {
        guard let document = data as? JSON, let hourly = document.object("hourly") else {
            throw OpenMeteoFailure.invalidPayload
        }
        func number(_ field: String, at index: Int) -> Double? {
            guard let values = hourly[field] as? [Any], values.indices.contains(index) else { return nil }
            return hourNumber(values[index])
        }
        let times = hourly["time"] as? [Any] ?? []
        let points = times.indices.compactMap { index -> HourlyWeatherPoint? in
            guard let epoch = hourNumber(times[index]), let temp = number("temperature_2m", at: index) else { return nil }
            let label = wmo(number("weather_code", at: index).flatMap(boundedCode) ?? -1, night: number("is_day", at: index) == 0)
            return HourlyWeatherPoint(time: Date(timeIntervalSince1970: epoch), temperature: temp,
                feelsLike: number("apparent_temperature", at: index), precipitation: probability(number("precipitation_probability", at: index)),
                condition: label.0, icon: label.1)
        }
        let zone = TimeZone(identifier: document.string("timezone")) ?? TimeZone(secondsFromGMT: document.number("utc_offset_seconds") ?? 0) ?? TimeZone(secondsFromGMT: 0)!
        return try hourlyReport(points, timeZone: zone, source: "Open-Meteo", now: now)
    }

    static func decodeChinaHourly(_ data: Any, now: Date = .now) throws -> HourlyWeatherReport {
        guard let raw = data as? [JSON] else { throw WeatherFailure("华风爱科没有返回逐小时数据。") }
        let iso = ISO8601DateFormatter()
        let isoFraction = ISO8601DateFormatter()
        isoFraction.formatOptions.insert(.withFractionalSeconds)
        let offset = raw.lazy.compactMap { hourZone($0.string("DateTime")) }.first
        let zone = offset ?? TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)!
        let points = raw.compactMap { item -> HourlyWeatherPoint? in
            let timestamp = item.string("DateTime")
            let date = hourNumber(item["EpochDateTime"]).map { Date(timeIntervalSince1970: $0) }
                ?? iso.date(from: timestamp) ?? isoFraction.date(from: timestamp)
            guard let date, let temp = hourlyCelsius(item.object("Temperature")) else { return nil }
            let day = item["IsDaylight"] as? Bool ?? true
            let phrase = item.string("IconPhrase")
            let local = localCondition(item.localSource, day: day)
            return HourlyWeatherPoint(time: date, temperature: temp,
                feelsLike: hourlyCelsius(item.object("RealFeelTemperature")),
                precipitation: probability(hourNumber(item["PrecipitationProbability"])),
                condition: local?.0 ?? (phrase.isEmpty ? "未知" : phrase),
                icon: local?.1 ?? chinaIcon(item.number("WeatherIcon") ?? -1, day: day))
        }
        return try hourlyReport(points, timeZone: zone, source: "华风爱科 · 中国天气通", now: now)
    }

    private static func hourlyReport(_ points: [HourlyWeatherPoint], timeZone: TimeZone, source: String, now: Date) throws -> HourlyWeatherReport {
        var seen = Set<Date>()
        let end = now.addingTimeInterval(24 * 3600)
        let future = points.sorted { $0.time < $1.time }.filter { $0.time >= now && $0.time <= end && seen.insert($0.time).inserted }
        guard !future.isEmpty else { throw WeatherFailure("该地区暂时没有未来 24 小时内的有效逐小时数据。") }
        return HourlyWeatherReport(points: Array(future.prefix(24)), timeZone: timeZone, source: source)
    }

    private static func hourNumber(_ value: Any?) -> Double? {
        let n = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap { Double($0) }
        guard let n, n.isFinite, abs(n) <= 10_000_000_000 else { return nil }
        return n
    }

    private static func boundedCode(_ d: Double) -> Int? { (0...999).contains(d) ? Int(d) : nil }
    private static func probability(_ d: Double?) -> Int? {
        guard let d, (0...100).contains(d) else { return nil }
        return Int(d.rounded())
    }

    private static func hourlyCelsius(_ value: JSON?) -> Double? {
        guard let value, let raw = hourNumber(value["Value"]) else { return nil }
        let unit = value.string("Unit").uppercased()
        let c: Double
        switch unit {
        case "C", "°C", "": c = raw
        case "F", "°F": c = (raw - 32) * 5 / 9
        default: return nil
        }
        return (-120...100).contains(c) ? c : nil
    }

    private static func hourZone(_ text: String) -> TimeZone? {
        if text.hasSuffix("Z") { return TimeZone(secondsFromGMT: 0) }
        let suffix = Array(text.suffix(6))
        guard suffix.count == 6, ["+","-"].contains(suffix[0]), suffix[3] == ":",
              let hours = Int(String(suffix[1...2])), let minutes = Int(String(suffix[4...5])), hours <= 18, minutes < 60 else { return nil }
        return TimeZone(secondsFromGMT: (suffix[0] == "-" ? -1 : 1) * (hours * 3600 + minutes * 60))
    }
}


enum QRegularWeatherDecoder {
    private static let name = RegularWeatherProvider.qWeather.name

    static func forecast(current: Data, daily: Data?) throws -> Forecast {
        let now = try object(current)
        guard let degrees = celsius(now["temperature"]), let temp = rounded(degrees), let condition = condition(now) else {
            throw WeatherFailure("和风天气未返回有效实况。")
        }
        let wind = now.object("wind")
        let feels = celsius(now["feelsLike"])
        let humidity = percent(now["humidity"])
        let speed = quantity(wind?["speed"], units: ["m/s": 3.6, "km/h": 1])
        let pressure = quantity(now["pressure"], units: ["hPa": 1, "Pa": 0.01, "kPa": 10])
        let sight = quantity(now["visibility"], units: ["km": 1, "m": 0.001])
        var metrics = WeatherMetrics()
        metrics.pressureName = "海平面气压"
        let fields: [(WeatherMeasure, Double?)] = [
            (.feelsLike, feels), (.humidity, humidity.map(Double.init)), (.windSpeed, speed),
            (.windDirection, finite(wind?.object("direction")?["degree"]).flatMap { (0...360).contains($0) ? $0 : nil }),
            (.windGust, quantity(now["windGust"], units: ["m/s": 3.6, "km/h": 1])),
            (.pressure, pressure), (.visibility, sight), (.uv, finite(now["uvIndex"]))
        ]
        for (key, value) in fields {
            if let value { metrics.current[key] = .init(value) }
        }
        let report = daily.flatMap { try? object($0) }
        var days: [WeatherDay] = []
        var seen = Set<String>()
        for item in report?["days"] as? [JSON] ?? [] {
            let stamp = item.object("daytime")?.string("forecastStartTime").nonEmptyWeatherString ?? item.string("forecastStartTime")
            guard let start = date(stamp) else { continue }
            let sourceDay = DashboardCalendar.dayKey(start)
            guard !seen.contains(sourceDay),
                  let high = celsius(item["temperatureMax"]).flatMap(rounded),
                  let low = celsius(item["temperatureMin"]).flatMap(rounded), low <= high,
                  let dayPart = item.object("daytime"), let label = Self.condition(dayPart) else { continue }
            let nightPart = item.object("nighttime")
            let dayRain = dayPart.object("precipitation")
            let nightRain = nightPart?.object("precipitation")
            let chance = percent(dayRain?["probability"])
            var detail = DailyMetricReport(date: sourceDay)
            if let average = celsius(item["temperatureAvg"]) { detail.values[.average] = .init(average) }
            if let uv = finite(item["uvIndexMax"]), uv >= 0 { detail.values[.maximumUV] = .init(uv) }
            if let chance { detail.values[.chance] = .init(Double(chance)) }
            if let d = quantity(dayRain?["amount"], units: ["mm": 1]), let n = quantity(nightRain?["amount"], units: ["mm": 1]),
               d >= 0, n >= 0 { detail.values[.precipitation] = .init(d + n) }
            seen.insert(sourceDay)
            days.append(.init(date: sourceDay, low: low, high: high, text: label.0, icon: label.1, rain: chance))
            metrics.days.append(detail)
        }
        let credits = attribution(now) + (days.isEmpty ? [] : report.map(attribution) ?? [])
        return Forecast(current: WeatherNow(temp: temp, feels: feels.flatMap(rounded), humidity: humidity, wind: speed.flatMap(rounded),
                        text: condition.0, icon: condition.1, updated: date(now.string("validTime")).map {
                            DashboardCalendar.dayKey($0) + " " + DashboardCalendar.clock($0, zone: DashboardCalendar.china)
                        } ?? ""),
                        days: days, source: name, metrics: metrics, attributions: unique(credits))
    }

    static func hourly(_ bytes: Data) throws -> HourlyWeatherReport {
        let data = try object(bytes)
        var seen = Set<Date>()
        var rows: [HourlyWeatherPoint] = []
        for item in data["hours"] as? [JSON] ?? [] {
            guard let time = date(item.string("forecastTime")), !seen.contains(time),
                  let temp = celsius(item["temperature"]), let label = condition(item) else { continue }
            seen.insert(time)
            rows.append(.init(time: time, temperature: temp, feelsLike: celsius(item["feelsLike"]),
                precipitation: percent(item.object("precipitation")?["probability"]), condition: label.0, icon: label.1))
        }
        guard !rows.isEmpty else { throw WeatherFailure("和风天气未返回有效逐小时预报。") }
        return HourlyWeatherReport(points: rows.sorted { $0.time < $1.time }, timeZone: DashboardCalendar.china,
                                   source: name, attributions: attribution(data))
    }

    private static func object(_ data: Data) throws -> JSON {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? JSON else {
            throw WeatherFailure("和风天气返回的数据格式有误。")
        }
        return obj
    }

    private static func finite(_ raw: Any?) -> Double? {
        guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }
    private static func rounded(_ d: Double) -> Int? { (-1000...100000).contains(d) ? Int(d.rounded()) : nil }
    private static func percent(_ value: Any?) -> Int? {
        guard let v = finite(value), (0...1).contains(v) else { return nil }
        return Int((v * 100).rounded())
    }
    private static func quantity(_ raw: Any?, units: [String: Double]) -> Double? {
        guard let obj = raw as? JSON, let number = finite(obj["value"]), let scale = units[obj.string("unit")] else { return nil }
        let scaled = number * scale
        return scaled.isFinite ? scaled : nil
    }
    private static func celsius(_ raw: Any?) -> Double? {
        guard let value = quantity(raw, units: ["°C": 1]), (-100...75).contains(value) else { return nil }
        return value
    }
    private static func date(_ raw: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let stamp = f.date(from: raw) { return stamp }
        f.formatOptions = [.withInternetDateTime]
        if let stamp = f.date(from: raw) { return stamp }
        if raw.range(of: #"T\d\d:\d\d(?:Z|[+-]\d\d:\d\d)$"#, options: .regularExpression) != nil {
            let index = raw.index(raw.startIndex, offsetBy: 16)
            return f.date(from: String(raw[..<index]) + ":00" + String(raw[index...]))
        }
        return nil
    }
    private static func condition(_ obj: JSON) -> (String, String)? {
        guard let c = obj.object("condition"), !c.string("text").isEmpty else { return nil }
        let code = Int(c.string("code")) ?? -1
        let name: String
        switch code {
        case 100: name = "sun"
        case 150: name = "night"
        case 300...304, 306...318, 350...351, 399: name = (302...304).contains(code) ? "storm" : "rain"
        case 305: name = "rain"
        case 400...499: name = "snow"
        case 500...599: name = "fog"
        default: name = "cloud"
        }
        return (c.string("text"), name)
    }
    private static func attribution(_ data: JSON) -> [String] {
        unique(data.object("metadata")?["attributions"] as? [String] ?? [])
    }
    private static func unique(_ value: [String]) -> [String] {
        var seen = Set<String>()
        return value.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}


struct QingyuOfflineCityIndex: Sendable {
    struct Entry: Sendable {
        let city: City
        let aliases: [String]
        let name: String
        let plainName: String
        let regions: [String]
    }
    let entries: [Entry]

    init(tsv: String) {
        entries = tsv.split(whereSeparator: \.isNewline).compactMap { row in
            let cells = row.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false)
            guard cells.count == 5, !cells[0].isEmpty, !cells[1].isEmpty,
                  let lat = Double(cells[2]), let lon = Double(cells[3]),
                  (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
            let city = City(name: String(cells[0]), region: String(cells[1]), lat: lat, lon: lon)
            return Entry(city: city, aliases: cells[4].split(separator: "|").map { Self.key(String($0)) },
                         name: Self.key(city.name), plainName: Self.key(Self.strip(city.name)),
                         regions: city.region.split(separator: "·").map { Self.key(Self.strip(String($0).trimmingCharacters(in: .whitespaces))) })
        }
    }

    static func key(_ input: String) -> String {
        input.folding(options: [.diacriticInsensitive, .widthInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isLetter || $0.isNumber }
    }

    static func strip(_ name: String) -> String {
        name.replacingOccurrences(of: "(特别行政区|特別行政區|自治区|自治區|自治州|自治县|自治縣|地区|地區|[省市县縣区區旗盟])$",
                                  with: "", options: .regularExpression)
    }

    func search(_ query: String) -> [City] {
        let term = Self.key(query)
        guard !term.isEmpty else { return [] }
        let words = query.split(whereSeparator: { $0.isWhitespace || "·,，/".contains($0) }).map { Self.key(String($0)) }
        let matches: [(Int, Int)] = entries.enumerated().compactMap { offset, row in
            let score: Int
            if term == row.name { score = 0 }
            else if term == row.plainName { score = 1 }
            else if row.aliases.contains(term) { score = 2 }
            else if row.regions.contains(where: { term == $0 + row.name || term == $0 + row.plainName })
                     || term == row.regions.joined() + row.plainName
                     || (words.count > 1 && words.allSatisfy { row.regions.contains($0) || row.name.contains($0) || row.aliases.contains($0) }) { score = 3 }
            else if row.name.hasPrefix(term) { score = 4 }
            else if row.aliases.contains(where: { $0.hasPrefix(term) }) { score = 5 }
            else if row.name.contains(term) { score = 6 }
            else if term.count >= 2 && row.aliases.contains(where: { $0.contains(term) }) { score = 7 }
            else if row.regions.contains(term) { score = 8 }
            else { return nil }
            return (score, offset)
        }
        return matches.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }
            .prefix(24).map { entries[$0.1].city }
    }

    func regions() -> [String] {
        Array(Set(entries.map { String($0.city.region.split(separator: "·").first ?? "").trimmingCharacters(in: .whitespaces) }))
            .filter { !$0.isEmpty }.sorted { $0.localizedCompare($1) == .orderedAscending }
    }

    func places(in province: String) -> [City] {
        entries.map(\.city).filter {
            String($0.region.split(separator: "·").first ?? "").trimmingCharacters(in: .whitespaces) == province
        }
    }
}

actor QingyuOfflineCities {
    static let shared = QingyuOfflineCities()
    private var index: QingyuOfflineCityIndex?

    private func read() -> QingyuOfflineCityIndex {
        if let index { return index }
        var data = Data()
        for index in 1...4 {
            guard let url = Bundle.main.url(forResource: "offline-cities-\(index)", withExtension: "part", subdirectory: "OfflineCities"),
                  let bytes = try? Data(contentsOf: url) else { return QingyuOfflineCityIndex(tsv: "") }
            data.append(bytes)
        }
        let loaded = QingyuOfflineCityIndex(tsv: String(data: data, encoding: .utf8) ?? "")
        index = loaded
        return loaded
    }

    func search(_ query: String) -> [City] { read().search(query) }
    func regions() -> [String] { read().regions() }
    func places(in province: String) -> [City] { read().places(in: province) }
}

private extension String { var nonEmptyWeatherString: String? { isEmpty ? nil : self } }
