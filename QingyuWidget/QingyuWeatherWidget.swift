import AppIntents
import SwiftUI
import WidgetKit

enum WidgetCity: String, AppEnum {
    case xining, xian, xianyang, lanzhou, beijing, shanghai, guangzhou, shenzhen, chengdu, chongqing, hangzhou, wuhan
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "城市" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [.xining:"西宁",.xian:"西安",.xianyang:"咸阳",.lanzhou:"兰州",.beijing:"北京",.shanghai:"上海",
         .guangzhou:"广州",.shenzhen:"深圳",.chengdu:"成都",.chongqing:"重庆",.hangzhou:"杭州",.wuhan:"武汉"]
    }
    var name: String {
        switch self {
        case .xining:"西宁"; case .xian:"西安"; case .xianyang:"咸阳"; case .lanzhou:"兰州"
        case .beijing:"北京"; case .shanghai:"上海"; case .guangzhou:"广州"; case .shenzhen:"深圳"
        case .chengdu:"成都"; case .chongqing:"重庆"; case .hangzhou:"杭州"; case .wuhan:"武汉"
        }
    }
    var city: City { WeatherAPI.cities.first { $0.name == name } ?? WeatherAPI.cities[0] }
}

struct WeatherWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "选择天气城市" }
    static var description: IntentDescription { "用 Open-Meteo 查看城市天气。小组件可单独选城市。" }
    @Parameter(title: "城市", default: .xining) var city: WidgetCity
    init() {}
}

struct WeatherWidgetEntry: TimelineEntry {
    var date: Date
    var city: WidgetCity
    var forecast: Forecast?
    var isPreview = false
}

struct WeatherWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherWidgetEntry {
        WeatherWidgetEntry(date: .now, city: .xining, forecast: nil, isPreview: true)
    }

    func snapshot(for configuration: WeatherWidgetIntent, in context: Context) async -> WeatherWidgetEntry {
        if context.isPreview { return WeatherWidgetEntry(date: .now,city: configuration.city,forecast: nil,isPreview: true) }
        return await makeEntry(configuration.city)
    }

    func timeline(for configuration: WeatherWidgetIntent, in context: Context) async -> Timeline<WeatherWidgetEntry> {
        let entry = await makeEntry(configuration.city)
        return Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(entry.forecast == nil ? 30 * 60 : 60 * 60)))
    }
    private func makeEntry(_ city: WidgetCity) async -> WeatherWidgetEntry {
        // Keep the extension standalone for personal sideloading, without App Group entitlements or shared keys.
        let report = try? await WeatherAPI.load(city.city, key: "")
        return WeatherWidgetEntry(date: .now, city: city, forecast: report)
    }
}

@main
struct QingyuWeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "QingyuWeatherWidget", intent: WeatherWidgetIntent.self, provider: WeatherWidgetProvider()) { entry in
            WeatherWidgetView(entry: entry)
        }
        .configurationDisplayName("晴屿天气")
        .description("随时看城市实况和气温。数据来自 Open-Meteo。")
        .supportedFamilies([.systemSmall,.systemMedium,.accessoryInline,.accessoryCircular,.accessoryRectangular])
    }
}

private struct WeatherWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: WeatherWidgetEntry
    private var now: WeatherNow? { entry.forecast?.current }
    private var day: WeatherDay? { entry.forecast?.days.first }
    private var degree: String { now.map { "\($0.temp)°" } ?? "—" }
    private var condition: String { now?.text ?? (entry.isPreview ? "当前天气" : "暂无天气") }
    private var symbol: String { widgetSymbol(now?.icon ?? "cloud") }
    private var url: URL? {
        var parts = URLComponents()
        parts.scheme = "qingyuweather"
        parts.host = "city"
        parts.queryItems = [URLQueryItem(name:"name",value:entry.city.name)]
        return parts.url
    }
    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label("\(entry.city.name) \(degree)", systemImage: symbol)
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: symbol).font(.system(size: 13,weight:.medium)).accessibilityHidden(true)
                        Text(degree).font(.system(size: 24,weight:.medium,design:.rounded)).monospacedDigit()
                    }
                    .accessibilityLabel("\(entry.city.name) \(degree)")
                }
            case .accessoryRectangular:
                VStack(alignment:.leading,spacing: 2) {
                    Label(entry.city.name, systemImage: symbol).font(.headline).widgetAccentable()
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
        .widgetURL(url)
    }
    private var summary: some View {
        VStack(alignment:.leading,spacing: 3) {
            Text(entry.city.name).font(.headline).lineLimit(1)
            Spacer(minLength: 2)
            HStack(spacing: 6) {
                Text(degree).font(.system(size: 39,weight:.light,design:.rounded))
                    .minimumScaleFactor(0.65).lineLimit(1).monospacedDigit()
                Image(systemName:symbol).font(.title3).symbolRenderingMode(.multicolor).accessibilityHidden(true)
            }
            Text(condition).font(.caption2).lineLimit(1)
            if let day { Text("高 \(day.high)°  低 \(day.low)°").font(.caption2).lineLimit(1).monospacedDigit() }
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
