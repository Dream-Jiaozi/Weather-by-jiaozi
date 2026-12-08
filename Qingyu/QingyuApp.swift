import SwiftUI

@main
struct QingyuApp: App {
    var body: some Scene {
        WindowGroup { WeatherHome() }
    }
}

private struct WeatherHome: View {
    @State private var city = SavedCity.load()
    @State private var key = WeatherKey.read()
    @State private var forecast: Forecast?
    @State private var failure: String?
    @State private var loading = true
    @State private var revision = 0
    @State private var sheet: Panel?

    enum Panel: String, Identifiable {
        case cities, sources
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let failure {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(forecast == nil ? "暂时没取到天气" : "刷新失败，仍显示上次数据", systemImage: "exclamationmark.circle")
                                .font(.headline)
                            Text(failure).font(.subheadline).foregroundStyle(.secondary)
                            Button("重试") { revision += 1 }.buttonStyle(.bordered).disabled(loading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(17)
                        .weatherPanel(radius: 23)
                    }

                    if let forecast {
                        hero(forecast)
                        if !forecast.days.isEmpty { week(forecast.days) }
                        metrics(forecast.current)
                    } else if loading {
                        VStack(spacing: 12) {
                            Text(city.name).font(.largeTitle)
                            ProgressView("读取天气…").tint(.white)
                        }.frame(maxWidth: .infinity).padding(.vertical, 56)
                    }

                    HStack {
                        Link(destination: URL(string: key.isEmpty ? "https://open-meteo.com/" : "https://platform.weathercn.com/")!) {
                            Label("数据：\(forecast?.source ?? (key.isEmpty ? "Open-Meteo" : "华风爱科"))", systemImage: "arrow.up.right")
                                .font(.footnote).foregroundStyle(.white.opacity(0.86))
                        }
                        Spacer()
                        Button { revision += 1 } label: {
                            Label("刷新", systemImage: "arrow.clockwise").font(.subheadline.weight(.medium))
                                .padding(.horizontal, 12).padding(.vertical, 8).liquidControl()
                        }
                        .buttonStyle(.plain)
                        .disabled(loading)
                    }
                    .padding(.horizontal, 4)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 14)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(backdrop.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .preferredColorScheme(.dark)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { sheet = .cities } label: { Label("城市",systemImage:"magnifyingglass") }
                        .accessibilityLabel("切换城市")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sheet = .sources } label: { Label("数据源",systemImage:"slider.horizontal.3") }
                        .accessibilityLabel("数据源")
                }
            }
            .sheet(item: $sheet) { item in
                switch item {
                case .cities:
                    CityPicker(key: key) { next in
                        if next != city { forecast = nil }
                        city = next
                        // Do not store provider-returned locations or identifiers.
                        if key.isEmpty { SavedCity.save(next) }
                        revision += 1
                    }
                case .sources:
                    SourcePicker(key: key) { next in
                        if next != key { forecast = nil }
                        if next.isEmpty != key.isEmpty {
                            city = key.isEmpty ? City(name: city.name, region: city.region, lat: city.lat, lon: city.lon) : SavedCity.load()
                        }
                        key = next
                        revision += 1
                    }
                }
            }
            .task(id: revision) { await reload() }
            .onOpenURL { url in
                guard url.scheme == "qingyuweather", url.host == "city",
                      let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                      let name = params.first(where: { $0.name == "name" })?.value,
                      let chosen = WeatherAPI.cities.first(where: { $0.name == name }) else { return }
                if chosen != city {
                    forecast = nil
                    city = chosen
                    if key.isEmpty { SavedCity.save(chosen) }
                }
                revision += 1
            }
        }
    }

    private var backdrop: some View {
        let theme = forecast?.current.icon ?? "cloud"
        let sky: [Color]
        let glow: Color
        switch theme {
        case "sun": sky = [Color(red:0.10,green:0.30,blue:0.63), Color(red:0.26,green:0.56,blue:0.80), Color(red:0.11,green:0.32,blue:0.55)]; glow = .orange
        case "night": sky = [Color(red:0.03,green:0.07,blue:0.19), Color(red:0.10,green:0.18,blue:0.36), Color(red:0.05,green:0.11,blue:0.25)]; glow = .indigo
        case "snow", "fog": sky = [Color(red:0.21,green:0.32,blue:0.49), Color(red:0.43,green:0.55,blue:0.66), Color(red:0.21,green:0.36,blue:0.48)]; glow = .white
        case "rain", "storm": sky = [Color(red:0.09,green:0.14,blue:0.22), Color(red:0.24,green:0.33,blue:0.45), Color(red:0.13,green:0.22,blue:0.30)]; glow = .cyan
        default: sky = [Color(red:0.15,green:0.28,blue:0.49), Color(red:0.34,green:0.51,blue:0.68), Color(red:0.15,green:0.30,blue:0.49)]; glow = .white
        }
        return ZStack {
            LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [glow.opacity(theme == "sun" ? 0.44 : 0.26), .clear], center: .topTrailing, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Color.white.opacity(theme == "night" ? 0.09 : 0.21), .clear], center: UnitPoint(x: 0.10, y: 0.36), startRadius: 5, endRadius: 250)
            if ["night","rain","storm","snow"].contains(theme) {
                Canvas { ctx, size in
                    for i in 0..<48 {
                        let x = size.width * CGFloat(i * 47 % 101) / 101
                        let y = size.height * CGFloat(i * 73 % 97) / 97
                        if theme == "rain" || theme == "storm" {
                            var line = Path()
                            line.move(to: CGPoint(x:x,y:y))
                            line.addLine(to: CGPoint(x:x-4,y:y+12))
                            ctx.stroke(line, with: .color(.white.opacity(0.12)), lineWidth: 1)
                        } else {
                            let dot = CGFloat(i % 3 + 1)
                            ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:dot,height:dot)), with: .color(.white.opacity(i % 4 == 0 ? 0.43 : 0.19)))
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    @MainActor private func reload() async {
        loading = true
        failure = nil
        let selected = city
        let selectedKey = key
        do {
            let report = try await WeatherAPI.load(selected, key: selectedKey)
            try Task.checkCancellation()
            forecast = report
            loading = false
        } catch {
            guard !Task.isCancelled else { return }
            failure = message(error)
            loading = false
        }
    }

    private func hero(_ report: Forecast) -> some View {
        let now = report.current
        return VStack(spacing: 3) {
            Text(city.name).font(.system(size: 35, weight: .medium)).accessibilityAddTraits(.isHeader)
            if !city.region.isEmpty && city.region != city.name {
                Text(city.region).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.76))
            }
            Text("\(now.temp)°")
                .font(.system(size: 100, weight: .ultraLight)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).accessibilityLabel("气温 \(now.temp) 摄氏度")
            Label { Text(now.text) } icon: {
                Image(systemName: symbol(now.icon)).symbolRenderingMode(.multicolor).accessibilityHidden(true)
            }
            .font(.title3.weight(.semibold))
            if let first = report.days.first {
                Text("最高 \(first.high)°   最低 \(first.low)°")
                    .font(.headline).foregroundStyle(.white.opacity(0.92)).monospacedDigit().padding(.top, 4)
            }
            if !now.updated.isEmpty {
                Text("更新于 \(now.updated)").font(.caption).foregroundStyle(.white.opacity(0.75)).padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity).padding(.top, 22).padding(.bottom, 24)
        .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 5)
    }

    private func metrics(_ now: WeatherNow) -> some View {
        HStack(spacing: 9) {
            metric("体感", now.feels.map { "\($0)°" }, "thermometer.medium")
            metric("湿度", now.humidity.map { "\($0)%" }, "drop")
            metric("风速", now.wind.map { "\($0) km/h" }, "wind")
        }
    }

    private func metric(_ title: String, _ value: String?, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: icon).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.76))
            Text(value ?? "—").font(.system(.callout, design: .rounded).weight(.semibold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13).weatherPanel(radius: 19)
        .accessibilityElement(children: .combine)
    }

    private func week(_ days: [WeatherDay]) -> some View {
        let floor = days.map(\.low).min() ?? 0
        let ceiling = max(floor + 1, days.map(\.high).max() ?? 1)
        return VStack(alignment: .leading, spacing: 0) {
            Label("未来 \(days.count) 天预报", systemImage: "calendar")
                .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.76))
                .padding(.bottom, 9).accessibilityAddTraits(.isHeader)
            ForEach(days) { day in
                let isFirst = day.id == days.first?.id
                Rectangle().fill(.white.opacity(0.17)).frame(height: 1).accessibilityHidden(true)
                HStack(spacing: 8) {
                    Text(isFirst ? "今天" : shortDate(day.date))
                        .font(.subheadline.weight(.semibold)).frame(width: 45, alignment: .leading)
                    VStack(spacing: 2) {
                        Image(systemName: symbol(day.icon)).symbolRenderingMode(.multicolor).font(.body.weight(.medium))
                        if let chance = day.rain, chance > 0 {
                            Text("\(chance)%").font(.caption2.weight(.semibold)).foregroundStyle(Color(red:0.51,green:0.88,blue:0.99))
                        }
                    }
                    .frame(width: 36)
                    .accessibilityLabel(day.text + (day.rain.map { "，降水概率 \($0)%" } ?? ""))
                    Text("\(day.low)°").foregroundStyle(.white.opacity(0.75)).frame(width: 31, alignment: .trailing)
                    temperatureTrack(day, baseline: floor, top: ceiling)
                    Text("\(day.high)°").fontWeight(.semibold).frame(width: 31, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit().padding(.vertical, 9)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(15).weatherPanel(radius: 24)
    }

    private func temperatureTrack(_ day: WeatherDay, baseline: Int, top: Int) -> some View {
        GeometryReader { geo in
            let span = CGFloat(max(top - baseline, 1))
            let start = min(max(CGFloat(day.low - baseline) / span, 0), 1) * geo.size.width
            let end = min(max(CGFloat(day.high - baseline) / span, 0), 1) * geo.size.width
            let line = min(geo.size.width, max(5, end - start))
            ZStack(alignment: .leading) {
                Capsule().fill(.black.opacity(0.30))
                Capsule().fill(LinearGradient(colors: day.high <= 0 ? [.cyan, .blue] : [.cyan, .mint, .yellow],
                                             startPoint: .leading, endPoint: .trailing))
                    .frame(width: line).offset(x: min(start, max(0, geo.size.width - line)))
            }
        }
        .frame(minWidth: 12, maxWidth: .infinity).frame(height: 5)
        .accessibilityHidden(true)
    }

}

private struct CityPicker: View {
    let key: String
    let onSelect: (City) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var matches: [City] = []
    @State private var isSearching = false
    @State private var failure: String?

    var body: some View {
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            List {
                if term.isEmpty {
                    Section("常用城市") { ForEach(WeatherAPI.cities.prefix(10)) { row($0) } }
                } else {
                    if isSearching { ProgressView("搜索中…") }
                    if let failure { Text(failure).foregroundStyle(.secondary) }
                    if matches.isEmpty && !isSearching && failure == nil { Text("没找到城市，试试全名或拼音。").foregroundStyle(.secondary) }
                    ForEach(matches) { row($0) }
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "城市名或拼音")
            .navigationTitle("切换城市")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .task(id: term) {
                guard !term.isEmpty else { matches = []; failure = nil; isSearching = false; return }
                matches = WeatherAPI.cities.filter { $0.name.contains(term) }
                failure = nil
                isSearching = true
                do {
                    try await Task.sleep(for: .milliseconds(300))
                    let found = try await WeatherAPI.search(term, key: key)
                    try Task.checkCancellation()
                    matches = found
                    isSearching = false
                } catch {
                    guard !Task.isCancelled else { return }
                    failure = message(error)
                    isSearching = false
                }
            }
        }
    }

    private func row(_ city: City) -> some View {
        Button {
            onSelect(city)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(city.name).foregroundStyle(.primary)
                    if !city.region.isEmpty && city.region != city.name {
                        Text(city.region).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SourcePicker: View {
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var isHuafeng: Bool
    @State private var draft: String
    @State private var error: String?

    init(key: String, onSave: @escaping (String) -> Void) {
        self.onSave = onSave
        _isHuafeng = State(initialValue: !key.isEmpty)
        _draft = State(initialValue: key)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("服务") {
                    Picker("数据源", selection: $isHuafeng) {
                        Text("Open-Meteo（免密钥）").tag(false)
                        Text("华风爱科").tag(true)
                    }
                    .pickerStyle(.inline)
                }
                if isHuafeng {
                    Section("华风爱科标准 OpenAPI") {
                        SecureField("OpenAPI Key", text: $draft)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Text("Key 加密保存在这台设备的钥匙串，不会内置到安装包。").font(.footnote).foregroundStyle(.secondary)
                        Link("查看华风爱科文档", destination: URL(string: "https://platform.weathercn.com/doc/api/")!)
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("天气数据源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let clean = isHuafeng ? draft.trimmingCharacters(in: .whitespacesAndNewlines) : ""
                        if isHuafeng && (!(4...256).contains(clean.count) || clean.contains(where: \.isWhitespace)) {
                            error = "请填写有效的华风爱科 OpenAPI Key。"
                            return
                        }
                        guard WeatherKey.save(clean) else { error = "钥匙串保存失败，请重试。"; return }
                        onSave(clean)
                        dismiss()
                    }.fontWeight(.semibold)
                }
            }
        }
    }
}

private enum SavedCity {
    static func load() -> City {
        guard let data = UserDefaults.standard.data(forKey: "preferred-city"),
              let city = try? JSONDecoder().decode(City.self, from: data) else { return WeatherAPI.cities[0] }
        return city
    }
    static func save(_ city: City) {
        var city = city
        city.locationKey = nil
        if let data = try? JSONEncoder().encode(city) { UserDefaults.standard.set(data, forKey: "preferred-city") }
    }
}

private extension View {
    func weatherPanel(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(.black.opacity(0.26), in: shape)
            .overlay { shape.strokeBorder(.white.opacity(0.15), lineWidth: 1) }
    }

    @ViewBuilder func liquidControl() -> some View {
        if #available(iOS 26.0, *) { glassEffect(.regular.interactive(), in: .capsule) }
        else { background(.regularMaterial, in: Capsule()) }
    }
}

private func message(_ error: Error) -> String {
    if let localized = error as? LocalizedError, let detail = localized.errorDescription,
       detail.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) { return detail }
    if let e = error as? URLError, e.code == .timedOut { return "天气服务响应超时，请稍后重试。" }
    return "暂时连不上天气服务，请检查网络或数据源设置。"
}

private func shortDate(_ value: String) -> String {
    let part = value.split(separator: "-")
    guard part.count == 3, let month = Int(part[1]), let day = Int(part[2]) else { return value }
    return "\(month)/\(day)"
}

private func symbol(_ icon: String) -> String {
    switch icon {
    case "sun": return "sun.max.fill"
    case "night": return "moon.stars.fill"
    case "rain": return "cloud.rain.fill"
    case "snow": return "cloud.snow.fill"
    case "storm": return "cloud.bolt.rain.fill"
    case "fog": return "cloud.fog.fill"
    default: return "cloud.sun.fill"
    }
}
