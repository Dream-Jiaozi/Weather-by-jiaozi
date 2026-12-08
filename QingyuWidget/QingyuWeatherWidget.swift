import SwiftUI
import WidgetKit

struct WeatherWidgetEntry: TimelineEntry {
    var date: Date
    var cityName = "晴屿天气"
    var sourceName: String? = nil
    var forecast: Forecast?
    var detail: String
}

struct WeatherWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeatherWidgetEntry {
        WeatherWidgetEntry(date: .now, cityName: "我的城市", forecast: nil, detail: "跟随 App 城市")
    }

    func getSnapshot(in context: Context, completion: @escaping (WeatherWidgetEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(await entry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeatherWidgetEntry>) -> Void) {
        Task {
            let item = await entry()
            let minutes: TimeInterval = item.forecast == nil ? 20 : 60
            completion(Timeline(entries: [item], policy: .after(item.date.addingTimeInterval(minutes * 60))))
        }
    }

    private func entry() async -> WeatherWidgetEntry {
        let selection: WidgetWeatherSelection
        switch WidgetWeatherSync.read() {
        case .available(let current): selection = current
        case .noSharedPermission:
            return WeatherWidgetEntry(date: .now, forecast: nil, detail: "签名未启用同步")
        case .locked:
            return WeatherWidgetEntry(date: .now, forecast: nil, detail: "首次解锁后同步")
        case .notConfigured:
            return WeatherWidgetEntry(date: .now, forecast: nil, detail: "请在 App 选择城市")
        case .unavailable:
            return WeatherWidgetEntry(date: .now, forecast: nil, detail: "共享钥匙串不可用")
        }
        let report = try? await WeatherAPI.load(selection.city, key: selection.key)
        // A request from the old city or provider must not be shown after a switch.
        guard case .available(let current) = WidgetWeatherSync.read() else {
            return WeatherWidgetEntry(date: .now, forecast: nil, detail: "打开 App 完成同步")
        }
        guard selection == current else {
            return WeatherWidgetEntry(date: .now, cityName: current.name, sourceName: current.provider, forecast: nil, detail: "正在同步")
        }
        return WeatherWidgetEntry(date: .now, cityName: current.name, sourceName: current.provider, forecast: report,
                                  detail: report == nil ? "天气暂不可用" : "")
    }
}

@main
struct QingyuWeatherWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetWeatherSync.kind, provider: WeatherWidgetProvider()) { entry in
            WeatherWidgetView(entry: entry)
        }
        .configurationDisplayName("晴屿天气")
        .description("自动跟随晴屿天气里的城市和数据源。")
        .supportedFamilies([.systemSmall,.systemMedium,.accessoryInline,.accessoryCircular,.accessoryRectangular])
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
    private let url = URL(string: "qingyuweather://weather")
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
                    .accessibilityLabel("\(entry.cityName) \(degree)")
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
        .widgetURL(url)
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
            Text(condition).font(.caption2).lineLimit(1)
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
