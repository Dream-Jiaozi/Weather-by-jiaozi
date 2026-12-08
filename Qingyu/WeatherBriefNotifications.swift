import Foundation
import SwiftUI
import UIKit
import UserNotifications

@MainActor
enum WeatherBriefNotifications {
    private static var pendingUpdate: Task<Void, Never>?

    static func replace(city: City, hourly: HourlyWeatherReport?, air: AirQualityCN?, airFetchedAt: Date? = nil) {
        let defaults = UserDefaults.standard
        let prefs = Dictionary(uniqueKeysWithValues: BriefPeriod.allCases.filter { defaults.bool(forKey: $0.enabledKey) }
            .map { ($0, $0.readMinute(defaults)) })
        let previous = pendingUpdate
        previous?.cancel()
        pendingUpdate = Task { @MainActor in
            await previous?.value
            guard !Task.isCancelled else { return }
            let center = UNUserNotificationCenter.current()
            let stillPending = await center.pendingNotificationRequests()
            guard !Task.isCancelled else { return }
            let owned = stillPending.map(\.identifier).filter { $0.hasPrefix(WeatherBriefPlan.prefix) }
            if !owned.isEmpty { center.removePendingNotificationRequests(withIdentifiers: owned) }
            guard !prefs.isEmpty else { return }
            let status = (await center.notificationSettings()).authorizationStatus
            guard !Task.isCancelled, LocalNotificationTest.mayDeliver(status) else { return }
            let hours = hourly?.points.map { BriefForecastHour(date: $0.time, condition: $0.condition, feels: $0.feelsLike) } ?? []
            let observed = air.flatMap { aq in
                (aq.observedAt ?? airFetchedAt).map {
                    BriefAirObservation(observedAt: $0, category: aq.category, isFetchTime: aq.observedAt == nil,
                                        validUntil: airFetchedAt?.addingTimeInterval(3600))
                }
            }
            let calendar = Calendar.current
            let isDistrict = city.region.hasSuffix("区") && !city.region.hasSuffix("自治区") && !city.region.hasSuffix("特别行政区")
            let location = isDistrict ? city.region : city.name
            let plan = WeatherBriefPlan.make(now: .now, calendar: calendar, city: location, enabled: prefs, forecast: hours, air: observed)
            var triggersCalendar = Calendar(identifier: .gregorian)
            triggersCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
            for entry in plan {
                guard !Task.isCancelled else { return }
                let content = UNMutableNotificationContent()
                content.title = entry.title
                content.body = entry.body
                content.sound = .default
                // Pin the chosen occurrence of an ambiguous DST hour to its exact instant.
                var components = triggersCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: entry.date)
                components.calendar = triggersCalendar
                components.timeZone = triggersCalendar.timeZone
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                guard let next = trigger.nextTriggerDate(), abs(next.timeIntervalSince(entry.date)) < 1 else { continue }
                try? await center.add(.init(identifier: entry.id, content: content, trigger: trigger))
            }
        }
    }
}

@MainActor
struct WeatherBriefSettings: View {
    let reschedule: () -> Void

    var body: some View {
        Section {
            BriefSettingRow(title: "早间天气报", enabledKey: BriefPeriod.morning.enabledKey, minuteKey: BriefPeriod.morning.minuteKey,
                            defaultMinute: BriefPeriod.morning.defaultMinute, reschedule: reschedule)
            BriefSettingRow(title: "晚间天气报", enabledKey: BriefPeriod.evening.enabledKey, minuteKey: BriefPeriod.evening.minuteKey,
                            defaultMinute: BriefPeriod.evening.defaultMinute, reschedule: reschedule)
        } header: {
            Text("早晚天气报")
        } footer: {
            Text("按手机当地时间各安排未来两次。发送时不会后台定位或联网；打开或刷新 App 可续排并更新。无对应时段预报时，只提醒你打开 App。")
        }
    }
}

@MainActor
private struct BriefSettingRow: View {
    let title: String
    let reschedule: () -> Void
    @AppStorage private var enabled: Bool
    @AppStorage private var minutes: Int
    @State private var busy = false
    @State private var errorText: String?

    init(title: String, enabledKey: String, minuteKey: String, defaultMinute: Int, reschedule: @escaping () -> Void) {
        self.title = title
        self.reschedule = reschedule
        _enabled = AppStorage(wrappedValue: false, enabledKey)
        _minutes = AppStorage(wrappedValue: defaultMinute, minuteKey)
    }

    private var clock: Binding<Date> {
        Binding {
            let calendar = Calendar.current
            let m = min(max(minutes, 0), 1439)
            let reference = calendar.startOfDay(for: .now)
            return calendar.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: reference) ?? reference
        } set: { chosen in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: chosen)
            minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            if enabled { reschedule() }
        }
    }

    var body: some View {
        Toggle(title, isOn: Binding(get: { enabled }, set: changeEnabled))
            .disabled(busy)
        DatePicker(title + "时间", selection: clock, displayedComponents: .hourAndMinute)
        if let errorText {
            Text(errorText).font(.footnote).foregroundStyle(.secondary)
            Button("打开系统通知设置") {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            }
        }
    }

    private func changeEnabled(_ requested: Bool) {
        guard !busy else { return }
        errorText = nil
        guard requested else {
            enabled = false
            reschedule()
            return
        }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            let center = UNUserNotificationCenter.current()
            var status = (await center.notificationSettings()).authorizationStatus
            if status == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                status = (await center.notificationSettings()).authorizationStatus
            }
            guard LocalNotificationTest.mayDeliver(status) else {
                errorText = "没能开启天气报，请先允许通知。"
                return
            }
            enabled = true
            reschedule()
        }
    }
}
