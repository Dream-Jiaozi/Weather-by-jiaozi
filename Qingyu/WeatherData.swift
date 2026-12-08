import Foundation
import Security

struct City: Identifiable, Codable, Equatable {
    var name: String
    var region: String
    var lat: Double
    var lon: Double
    var locationKey: String? = nil
    var id: String { "\(name)|\(region)|\(lat)|\(lon)" }
}

struct WeatherNow {
    var temp: Int
    var feels: Int?
    var humidity: Int?
    var wind: Int?
    var text: String
    var icon: String
    var updated: String
}

struct WeatherDay: Identifiable {
    var date: String
    var low: Int
    var high: Int
    var text: String
    var icon: String
    var rain: Int?
    var id: String { date }
}

struct Forecast {
    var current: WeatherNow
    var days: [WeatherDay]
    var source: String
    var locationKey: String? = nil
}

struct WeatherAlert: Identifiable {
    var id: String
    var title: String
    var source: String
    var detail: String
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
    static func load(_ city: City, key: String) async throws -> Forecast {
        let k = try validated(key)
        guard abs(city.lat)<=90, abs(city.lon)<=180 else { throw WeatherFailure("城市坐标无效，请重新选择。") }
        if !k.isEmpty { return try await loadChina(city, k) }
        let value = try await fetch("api.open-meteo.com", "/v1/forecast", [
            "latitude":String(city.lat),"longitude":String(city.lon),"timezone":"Asia/Shanghai","forecast_days":"7",
            "current":"temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day",
            "daily":"weather_code,temperature_2m_min,temperature_2m_max,precipitation_probability_max"
        ])
        guard let doc=value as? JSON, let n=doc.object("current"), let d=doc.object("daily"), let temp=n.number("temperature_2m") else {
            throw WeatherFailure("天气服务没有返回有效实况。")
        }
        let label = wmo(n.number("weather_code") ?? -1, night:n.number("is_day") == 0)
        let current = WeatherNow(temp:temp,feels:n.number("apparent_temperature"),humidity:n.number("relative_humidity_2m"),wind:n.number("wind_speed_10m"),text:label.0,icon:label.1,updated:observationTime(n.string("time")))
        let dates=d["time"] as? [String] ?? [], lows=d["temperature_2m_min"] as? [Any] ?? [], highs=d["temperature_2m_max"] as? [Any] ?? []
        let codes=d["weather_code"] as? [Any] ?? [], rain=d["precipitation_probability_max"] as? [Any] ?? []
        let days=dates.indices.compactMap { i -> WeatherDay? in
            guard lows.indices.contains(i), highs.indices.contains(i), let low=weatherInt(lows[i]), let high=weatherInt(highs[i]) else { return nil }
            let label=wmo(codes.indices.contains(i) ? weatherInt(codes[i]) ?? -1 : -1)
            return WeatherDay(date:dates[i],low:low,high:high,text:label.0,icon:label.1,rain:rain.indices.contains(i) ? weatherInt(rain[i]) : nil)
        }
        guard !days.isEmpty else { throw WeatherFailure("天气服务未返回逐日预报。") }
        return Forecast(current:current,days:days,source:"Open-Meteo")
    }
    private static func validated(_ key:String) throws -> String {
        let k=key.trimmingCharacters(in:.whitespacesAndNewlines)
        guard k.isEmpty || ((4...256).contains(k.count) && !k.contains(where: \.isWhitespace)) else { throw WeatherFailure("请检查华风爱科 OpenAPI Key。") }
        return k
    }
    private static func fetch(_ host: String, _ path: String, _ params: [String:String]) async throws -> Any {
        guard ["api.open-meteo.com","geocoding-api.open-meteo.com","openapi.weathercn.com"].contains(host) else { throw WeatherFailure("不支持此数据服务。") }
        var c=URLComponents(); c.scheme="https"; c.host=host; c.path=path
        c.queryItems=params.keys.sorted().map { URLQueryItem(name:$0,value:params[$0]) }
        c.percentEncodedQuery=c.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        guard let url=c.url else { throw WeatherFailure("无法构建天气请求。") }
        var req=URLRequest(url:url,cachePolicy:.useProtocolCachePolicy,timeoutInterval:12)
        req.setValue("application/json",forHTTPHeaderField:"Accept")
        do {
            let (data,response)=try await session.data(for:req)
            guard let http=response as? HTTPURLResponse else { throw WeatherFailure("天气服务响应无效。") }
            switch http.statusCode {
            case 200..<300: return try JSONSerialization.jsonObject(with:data)
            case 401,403: throw WeatherFailure("天气服务未授权，请检查华风爱科密钥和接口权限。")
            case 429: throw WeatherFailure("请求过多或额度已用完，请稍后重试。")
            default: throw WeatherFailure("天气服务暂不可用（HTTP \(http.statusCode)）。")
            }
        } catch let e as WeatherFailure { throw e }
        catch { try Task.checkCancellation(); throw WeatherFailure("天气服务连接或数据读取失败，请稍后重试。") }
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
    private static func loadChina(_ city:City, _ key:String) async throws -> Forecast {
        var id=city.locationKey ?? ""
        if !keyIsSafe(id) {
            let coords=String(format:"%.3f,%.3f",locale:Locale(identifier:"en_US_POSIX"),city.lat,city.lon)
            let value=try await china("/locations/v1/cities/geoposition/search.json",key,["q":coords])
            id=(value as? JSON).flatMap(decodeChinaCity)?.locationKey ?? ""
        }
        guard keyIsSafe(id) else { throw WeatherFailure("华风爱科无法识别该城市，请重新搜索。") }
        let nowValue=try await china("/currentconditions/v1/\(id).json",key,["details":"true"])
        let dailyValue=try await china("/forecasts/v1/daily/5day/\(id).json",key,["details":"true","metric":"true"])
        guard let n=(nowValue as? [JSON])?.first, let d=dailyValue as? JSON else { throw WeatherFailure("华风爱科没有返回有效天气数据。") }
        let src=n.localSource
        guard let temp=src?.number("Temperature") ?? n.metric("Temperature") else { throw WeatherFailure("华风爱科缺少温度数据。") }
        let isDay=(n["IsDayTime"] as? Bool) ?? true
        let local=localCondition(src,day:isDay)
        let label=n.string("WeatherText")
        let current=WeatherNow(temp:temp,feels:n.metric("RealFeelTemperature"),humidity:n.number("RelativeHumidity"),wind:n.object("Wind")?.metric("Speed"),text:local?.0 ?? (label.isEmpty ? "未知" : label),icon:local?.1 ?? chinaIcon(n.number("WeatherIcon") ?? -1,day:isDay),updated:observationTime(n.string("LocalObservationDateTime")))
        let raw=d.objects("DailyForecasts")
        let days=raw.compactMap { item -> WeatherDay? in
            guard let t=item.object("Temperature"), let low=t.object("Minimum")?.number("Value"), let high=t.object("Maximum")?.number("Value") else { return nil }
            let date=String(item.string("Date").prefix(10)); guard !date.isEmpty else { return nil }
            let day=item.object("Day") ?? [:], night=item.object("Night")
            let lc=localCondition(day.localSource,day:true), txt=day.string("IconPhrase")
            let chance=[day.number("PrecipitationProbability"),night?.number("PrecipitationProbability")].compactMap { $0 }.max()
            return WeatherDay(date:date,low:low,high:high,text:lc?.0 ?? (txt.isEmpty ? "未知" : txt),icon:lc?.1 ?? chinaIcon(day.number("Icon") ?? -1),rain:chance)
        }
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
        return Forecast(current:current,days:days,source:names.joined(separator:" · "),locationKey:id)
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
            return WeatherAlert(id: id, title: title, source: source, detail: [detail, source].filter { !$0.isEmpty }.joined(separator: "\n"))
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

/// One device-local keychain record lets the app and its signed widget read the
/// same selection atomically. It is not written to preferences, URLs, or logs.
struct WidgetWeatherSelection: Codable, Equatable {
    private static let schema = 1
    let version: Int
    let name: String
    let region: String
    let latitude: Double
    let longitude: Double
    let key: String

    init?(city: City, key: String) {
        let name = city.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 100, city.region.count <= 150,
              city.lat.isFinite, city.lon.isFinite, abs(city.lat) <= 90, abs(city.lon) <= 180,
              clean.isEmpty || ((4...256).contains(clean.count) && !clean.contains(where: \.isWhitespace)) else { return nil }
        self.version = Self.schema
        self.name = name
        self.region = city.region
        self.latitude = city.lat
        self.longitude = city.lon
        self.key = clean
    }

    var city: City { City(name: name, region: region, lat: latitude, lon: longitude) }
    var provider: String { key.isEmpty ? "Open-Meteo" : "华风爱科" }

    static func decode(_ data: Data) -> Self? {
        guard data.count <= 4096,
              let wire = try? JSONDecoder().decode(Self.self, from: data), wire.version == schema else { return nil }
        return Self(city: wire.city, key: wire.key)
    }
}

enum WidgetWeatherSync {
    static let kind = "QingyuWeatherWidget"
    private static let suffix = "com.dreamjiaozi.qingyu.widget-sync"
    enum ReadResult {
        case available(WidgetWeatherSelection)
        case notConfigured
        case locked
        case noSharedPermission
        case unavailable
    }

    enum WriteResult {
        case changed, unchanged, locked, noSharedPermission, unavailable
    }

    private static func identityQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "qingyu") + ".widget-signing-prefix",
            kSecAttrAccount as String: "local-prefix-probe"
        ]
    }

    /// Read the actual signed App ID prefix, which can differ from the team ID
    /// for legacy profiles or change when the owner signs a downloaded build.
    private static func keychainQuery() -> [String: Any]? {
        let identity = identityQuery()
        var read = identity
        read[kSecReturnAttributes as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        var status = SecItemCopyMatching(read as CFDictionary, &result)
        if status == errSecItemNotFound {
            var probe = identity
            probe[kSecValueData as String] = Data([1])
            probe[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(probe as CFDictionary, nil)
            guard added == errSecSuccess || added == errSecDuplicateItem else { return nil }
            status = SecItemCopyMatching(read as CFDictionary, &result)
        }
        guard status == errSecSuccess,
              let attributes = result as? [String: Any],
              let privateGroup = attributes[kSecAttrAccessGroup as String] as? String,
              let dot = privateGroup.firstIndex(of: "."), dot != privateGroup.startIndex else { return nil }
        let prefix = String(privateGroup[..<dot])
        guard prefix.count <= 32, prefix.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) }) else { return nil }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: suffix,
            kSecAttrAccount as String: "active-city-and-source-v1",
            kSecAttrAccessGroup as String: prefix + "." + suffix,
            kSecAttrSynchronizable as String: false
        ]
    }

    /// An unauthorized scoped read can be reported as "item not found".
    /// A marker with no user data distinguishes missing permission from no city.
    private static func checkSharedWrite(_ base: [String: Any]) -> OSStatus {
        var marker = base
        marker[kSecAttrAccount as String] = "shared-permission-check-v1"
        marker[kSecValueData as String] = Data([1])
        marker[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(marker as CFDictionary, nil)
        return status == errSecDuplicateItem ? errSecSuccess : status
    }

    static func read() -> ReadResult {
        guard let base = keychainQuery() else { return .unavailable }
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess:
            guard let data = result as? Data, let record = WidgetWeatherSelection.decode(data) else { return .unavailable }
            return .available(record)
        case errSecItemNotFound:
            switch checkSharedWrite(base) {
            case errSecSuccess: return .notConfigured
            case errSecMissingEntitlement: return .noSharedPermission
            case errSecInteractionNotAllowed: return .locked
            default: return .unavailable
            }
        case errSecMissingEntitlement: return .noSharedPermission
        case errSecInteractionNotAllowed: return .locked
        default: return .unavailable
        }
    }

    static func publish(_ selection: WidgetWeatherSelection) -> WriteResult {
        if case .available(let existing) = read(), existing == selection { return .unchanged }
        guard let query = keychainQuery(), let data = try? JSONEncoder().encode(selection) else { return .unavailable }
        let update = [kSecValueData as String: data] as CFDictionary
        var status = SecItemUpdate(query as CFDictionary, update)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(insert as CFDictionary, nil)
            if status == errSecDuplicateItem { status = SecItemUpdate(query as CFDictionary, update) }
        }
        switch status {
        case errSecSuccess:
            guard case .available(let verified) = read(), verified == selection else { return .unavailable }
            return .changed
        case errSecMissingEntitlement: return .noSharedPermission
        case errSecInteractionNotAllowed: return .locked
        default: return .unavailable
        }
    }
}
