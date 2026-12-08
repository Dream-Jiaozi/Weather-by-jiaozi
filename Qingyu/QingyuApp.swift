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
    @Environment(\.colorScheme) private var mode

    enum Panel: String, Identifiable {
        case cities, sources
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 7) {
                        Image(systemName: "location.circle")
                        Text(city.region.isEmpty || city.name == city.region ? city.name : "\(city.name) · \(city.region)")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)

                    if loading { ProgressView().frame(maxWidth: .infinity, alignment: .leading).accessibilityLabel("加载天气") }

                    if let failure {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(forecast == nil ? "暂时没取到天气" : "刷新失败，仍显示上次数据", systemImage: "exclamationmark.circle")
                                .font(.headline)
                            Text(failure).font(.subheadline).foregroundStyle(.secondary)
                            Button("重试") { revision += 1 }.buttonStyle(.bordered).disabled(loading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(17)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 23))
                    }

                    if let forecast {
                        hero(forecast.current)
                        metrics(forecast.current)
                        if !forecast.days.isEmpty { week(forecast.days) }
                    } else if loading {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(city.name).font(.largeTitle.weight(.light))
                            Text("正在读取天气…").font(.callout).foregroundStyle(.secondary)
                        }
                        .padding(24).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
                    }

                    HStack {
                        Link(destination: URL(string: key.isEmpty ? "https://open-meteo.com/" : "https://platform.weathercn.com/")!) {
                            Label("数据：\(forecast?.source ?? (key.isEmpty ? "Open-Meteo" : "华风爱科"))", systemImage: "arrow.up.right")
                                .font(.footnote)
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
                .padding(.horizontal, 18).padding(.vertical, 14)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(backdrop.ignoresSafeArea())
            .navigationTitle("晴屿天气")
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
        }
    }

    private var backdrop: LinearGradient {
        let colors: [Color] = mode == .dark ? [Color(red: 0.10, green: 0.16, blue: 0.28), Color(red: 0.07, green: 0.10, blue: 0.17)] :
            [Color(red: 0.86, green: 0.92, blue: 1), Color(red: 0.95, green: 0.97, blue: 1)]
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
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

    private func hero(_ now: WeatherNow) -> some View {
        let rain = ["rain", "storm", "fog", "snow"].contains(now.icon)
        let palette = now.icon == "night" || rain
            ? [Color(red: 0.12, green: 0.19, blue: 0.34), Color(red: 0.27, green: 0.37, blue: 0.57)]
            : [Color(red: 0.07, green: 0.22, blue: 0.45), Color(red: 0.21, green: 0.46, blue: 0.74)]
        return VStack(alignment: .leading, spacing: 13) {
            Text("当前天气").font(.caption.weight(.medium)).padding(.horizontal, 11).padding(.vertical, 6)
                .background(.white.opacity(0.16), in: Capsule())
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(now.temp)°").font(.system(size: 68, weight: .ultraLight, design: .rounded))
                        .monospacedDigit().accessibilityLabel("气温 \(now.temp) 摄氏度")
                    Text(now.text).font(.title3.weight(.semibold))
                }
                Spacer(minLength: 8)
                Image(systemName: symbol(now.icon)).symbolRenderingMode(.multicolor)
                    .font(.system(size: 60, weight: .medium)).accessibilityHidden(true)
            }
            if !now.updated.isEmpty { Text("数据时间 \(now.updated)").font(.footnote).foregroundStyle(.white.opacity(0.86)) }
        }
        .foregroundStyle(.white).padding(22)
        .background(LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 29))
    }

    private func metrics(_ now: WeatherNow) -> some View {
        HStack(spacing: 9) {
            metric("体感", now.feels.map { "\($0)°" }, "thermometer.medium")
            metric("湿度", now.humidity.map { "\($0)%" }, "drop")
            metric("风速", now.wind.map { "\($0) km/h" }, "wind")
        }
    }

    private func metric(_ title: String, _ value: String?, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text(value ?? "—").font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 19))
        .accessibilityElement(children: .combine)
    }

    private func week(_ days: [WeatherDay]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("未来 \(days.count) 天").font(.headline).padding(.bottom, 5)
                .accessibilityAddTraits(.isHeader)
            ForEach(days) { day in
                let isFirst = day.id == days.first?.id
                if !isFirst { Divider() }
                HStack(spacing: 9) {
                    Text(isFirst ? "今天" : shortDate(day.date)).font(.subheadline.weight(.medium)).frame(width: 49, alignment: .leading)
                    Image(systemName: symbol(day.icon)).font(.body.weight(.medium)).symbolRenderingMode(.multicolor)
                        .frame(width: 25).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.text).font(.subheadline)
                        if let rain = day.rain, rain > 0 { Text("降水 \(rain)%").font(.caption2).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 2)
                    Text("\(day.low)°").foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                    Text("\(day.high)°").fontWeight(.semibold).frame(width: 36, alignment: .trailing)
                }
                .monospacedDigit().padding(.vertical, 5)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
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
