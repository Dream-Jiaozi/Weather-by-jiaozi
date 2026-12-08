import AppIntents
import CryptoKit
import CoreLocation
import Foundation
import SwiftUI
import WidgetKit

struct WidgetRegion: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "地区" }
    static var defaultQuery: WidgetRegionQuery { WidgetRegionQuery() }
    let id: String
    let name: String
    let region: String
    let latitude: Double
    let longitude: Double
    var city: City { City(name: name, region: region, lat: latitude, lon: longitude) }
    var displayRepresentation: DisplayRepresentation {
        if region.isEmpty || region == name { return DisplayRepresentation(title: "\(name)") }
        return DisplayRepresentation(title: "\(name)", subtitle: "\(region)")
    }
    private struct Identity: Codable {
        let name: String
        let region: String
        let lat: Double
        let lon: Double
    }

    init?(_ value: City) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let identity = Identity(name: value.name, region: value.region, lat: value.lat, lon: value.lon)
        guard let data = try? encoder.encode(identity) else { return nil }
        self.init(identifier: data.base64EncodedString())
    }

    init?(identifier: String) {
        guard identifier.utf8.count <= 896,
              let data = Data(base64Encoded: identifier),
              let value = try? JSONDecoder().decode(Identity.self, from: data),
              !value.name.isEmpty, value.name.count <= 80, value.region.count <= 80,
              value.lat.isFinite, value.lon.isFinite, abs(value.lat) <= 90, abs(value.lon) <= 180 else { return nil }
        id = identifier
        name = value.name
        region = value.region
        latitude = value.lat
        longitude = value.lon
    }
}

struct WidgetRegionQuery: EntityStringQuery {
    func entities(for identifiers: [WidgetRegion.ID]) async throws -> [WidgetRegion] {
        identifiers.compactMap { WidgetRegion(identifier: $0) }
    }
    func suggestedEntities() async throws -> [WidgetRegion] {
        WeatherAPI.cities.prefix(10).compactMap { WidgetRegion($0) }
    }
    func entities(matching string: String) async throws -> [WidgetRegion] {
        let term = String(string.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        if term.isEmpty { return try await suggestedEntities() }
        if let point = coordinate(from: term), let entity = WidgetRegion(point) { return [entity] }
        // The Open-Meteo geocoder sometimes omits administrative districts;
        // keep this GeoNames district searchable in Chinese or pinyin.
        let normalized = term.replacingOccurrences(of: "咸阳市", with: "")
            .replacingOccurrences(of: "咸阳", with: "")
        if ["渭城区", "渭城", "weichengqu"].contains(normalized.lowercased()),
           let entity = WidgetRegion(City(name: "渭城区", region: "陕西 · 咸阳", lat: 34.31972, lon: 108.71222)) {
            return [entity]
        }
        let found = (try? await WeatherAPI.search(term, key: "")) ?? []
        try Task.checkCancellation()
        if !found.isEmpty { return found.compactMap { WidgetRegion($0) } }
        guard term.count >= 2 else { return [] }
        let geocoder = CLGeocoder()
        let places = (try? await geocoder.geocodeAddressString(term, in: nil, preferredLocale: Locale(identifier: "zh_CN"))) ?? []
        try Task.checkCancellation()
        return places.filter { $0.isoCountryCode == "CN" }.prefix(12).compactMap { place in
            guard let coordinates = place.location?.coordinate else { return nil }
            let name = place.subLocality ?? place.locality ?? place.name ?? term
            let details = [place.administrativeArea, place.locality].compactMap { $0 }.filter { $0 != name }
            return WidgetRegion(City(name: name, region: details.joined(separator: " · "),
                lat: coordinates.latitude, lon: coordinates.longitude))
        }
    }

    private func coordinate(from text: String) -> City? {
        let comma = text.replacingOccurrences(of: "，", with: ",")
        let fields = comma.split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count == 2, let lon = Double(fields[1].trimmingCharacters(in: .whitespaces)),
              lon.isFinite, abs(lon) <= 180 else { return nil }
        let left = fields[0].split(whereSeparator: \.isWhitespace)
        guard let last = left.last, let lat = Double(last), lat.isFinite, abs(lat) <= 90 else { return nil }
        let label = left.dropLast().joined(separator: " ")
        return City(name: label.isEmpty ? "自定义地区" : label, region: "", lat: lat, lon: lon)
    }
}

enum WidgetProviderChoice: String, AppEnum {
    case openMeteo, weatherCN
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "天气数据源" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [.openMeteo: "Open-Meteo（免密钥）", .weatherCN: "华风爱科"]
    }
    var sourceName: String { self == .weatherCN ? "华风爱科" : "Open-Meteo" }
}

struct WeatherWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "天气小组件" }
    static var description: IntentDescription { "每个小组件独立选择地区和天气数据源。" }
    @Parameter(title: "地区") var city: WidgetRegion?
    @Parameter(title: "数据源", default: .openMeteo) var provider: WidgetProviderChoice
    @Parameter(title: "华风爱科授权码（选填）") var pairingCode: String?
    init() {}
}

struct WeatherWidgetEntry: TimelineEntry {
    var date: Date
    var cityName = "晴屿天气"
    var sourceName: String? = nil
    var forecast: Forecast?
    var detail: String
    var action: URL? = URL(string: "qingyuweather://weather")
}

struct WeatherWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherWidgetEntry {
        WeatherWidgetEntry(date: .now, forecast: nil, detail: "长按选择地区")
    }

    func snapshot(for configuration: WeatherWidgetIntent, in context: Context) async -> WeatherWidgetEntry {
        if context.isPreview { return placeholder(in: context) }
        return await entry(configuration)
    }

    func timeline(for configuration: WeatherWidgetIntent, in context: Context) async -> Timeline<WeatherWidgetEntry> {
        let item = await entry(configuration)
        let minutes: TimeInterval = item.forecast == nil ? 20 : 60
        return Timeline(entries: [item], policy: .after(item.date.addingTimeInterval(minutes * 60)))
    }

    private func entry(_ configuration: WeatherWidgetIntent) async -> WeatherWidgetEntry {
        guard let region = configuration.city else {
            return WeatherWidgetEntry(date: .now, forecast: nil, detail: "长按编辑，选择地区")
        }
        let source = configuration.provider.sourceName
        var key = ""
        if configuration.provider == .weatherCN {
            guard let privateKey = try? WidgetCredentialLink.widgetPrivateKey() else {
                return WeatherWidgetEntry(date: .now, cityName: region.name, sourceName: source,
                                          forecast: nil, detail: "本机钥匙串不可用")
            }
            if let code = configuration.pairingCode, let credential = try? WidgetCredentialLink.open(code, for: privateKey) {
                key = credential
            } else {
                var url = URLComponents()
                url.scheme = "qingyuweather"
                url.host = "widget-key"
                url.queryItems = [URLQueryItem(name: "recipient", value: WidgetCredentialLink.encode(privateKey.publicKey.rawRepresentation))]
                return WeatherWidgetEntry(date: .now, cityName: region.name, sourceName: source, forecast: nil,
                    detail: "点此取授权码 " + WidgetCredentialLink.fingerprint(privateKey.publicKey), action: url.url)
            }
        }
        let report = try? await WeatherAPI.load(region.city, key: key)
        return WeatherWidgetEntry(date: .now, cityName: region.name, sourceName: source,
                                  forecast: report, detail: report == nil ? "天气暂不可用" : "")
    }
}

@main
struct QingyuWeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "QingyuWeatherWidget", intent: WeatherWidgetIntent.self, provider: WeatherWidgetProvider()) { entry in
            WeatherWidgetView(entry: entry)
        }
        .configurationDisplayName("晴屿天气")
        .description("长按编辑小组件，独立搜索地区和选择数据源。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

private struct WeatherWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: WeatherWidgetEntry
    private var now: WeatherNow? { entry.forecast?.current }
    private var day: WeatherDay? { entry.forecast?.days.first }
    private var degree: String { now.map { "\($0.temp)°" } ?? "—" }
    private var condition: String { now?.text ?? entry.detail }
    private var symbol: String { widgetSymbol(now?.icon ?? "cloud") }
    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label(now == nil ? condition : "\(entry.cityName) \(degree)", systemImage: symbol)
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: symbol).font(.system(size: 13,weight:.medium)).accessibilityHidden(true)
                        Text(degree).font(.system(size: 24,weight:.medium,design:.rounded)).monospacedDigit()
                    }
                    .accessibilityLabel(now == nil ? condition : "\(entry.cityName) \(degree)")
                }
            case .accessoryRectangular:
                VStack(alignment:.leading,spacing: 2) {
                    Label(entry.cityName, systemImage: symbol).font(.headline).widgetAccentable()
                    Text("\(degree) · \(condition)").font(.caption).lineLimit(1)
                    if let day { Text("高 \(day.high)°  低 \(day.low)°").font(.caption2).lineLimit(1) }
                }
                .frame(maxWidth:.infinity, maxHeight:.infinity, alignment:.leading)
            case .systemMedium:
                HStack(spacing: 13) {
                    summary
                    if let days = entry.forecast?.days, days.count > 1 {
                        VStack(alignment:.leading,spacing: 6) {
                            ForEach(Array(days.dropFirst().prefix(3))) { d in
                                HStack(spacing: 6) {
                                    Text(String(d.date.suffix(5)).replacingOccurrences(of:"-",with:"/"))
                                        .font(.caption2).foregroundStyle(.white.opacity(0.86)).frame(width:36,alignment:.leading)
                                    Image(systemName:widgetSymbol(d.icon)).font(.caption).symbolRenderingMode(.multicolor)
                                        .frame(width:17).accessibilityLabel(d.text)
                                    Text("\(d.low)° / \(d.high)°").font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1)
                                }
                            }
                        }
                        .padding(9).background(.white.opacity(0.14),in:RoundedRectangle(cornerRadius:15))
                    }
                }
                .foregroundStyle(.white)
            default:
                summary.foregroundStyle(.white)
            }
        }
        .containerBackground(for:.widget) { palette }
        .widgetURL(entry.action)
    }
    private var summary: some View {
        VStack(alignment:.leading,spacing: 3) {
            Text(entry.cityName).font(.headline).lineLimit(1)
            Spacer(minLength: 2)
            HStack(spacing: 6) {
                Text(degree).font(.system(size: 39,weight:.light,design:.rounded))
                    .minimumScaleFactor(0.65).lineLimit(1).monospacedDigit()
                Image(systemName:symbol).font(.title3).symbolRenderingMode(.multicolor).accessibilityHidden(true)
            }
            Text(condition).font(.caption2).lineLimit(2)
            if let day { Text("高 \(day.high)°  低 \(day.low)°").font(.caption2).lineLimit(1).monospacedDigit() }
            if let provider = entry.sourceName {
                Text(provider).font(.system(size: 9)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
    }
    @ViewBuilder private var palette: some View {
        switch family {
        case .accessoryInline,.accessoryCircular,.accessoryRectangular: Color.clear
        default:
            if now?.icon == "night" {
                LinearGradient(colors:[Color(red:0.09,green:0.15,blue:0.34),Color(red:0.22,green:0.35,blue:0.57)],
                               startPoint:.topLeading,endPoint:.bottomTrailing)
            } else {
                LinearGradient(colors:[Color(red:0.11,green:0.30,blue:0.63),Color(red:0.27,green:0.52,blue:0.74)],
                               startPoint:.topLeading,endPoint:.bottomTrailing)
            }
        }
    }
}

private func widgetSymbol(_ icon: String) -> String {
    switch icon {
    case "sun":"sun.max.fill"
    case "night":"moon.stars.fill"
    case "rain":"cloud.rain.fill"
    case "snow":"cloud.snow.fill"
    case "storm":"cloud.bolt.rain.fill"
    case "fog":"cloud.fog.fill"
    default:"cloud.sun.fill"
    }
}
