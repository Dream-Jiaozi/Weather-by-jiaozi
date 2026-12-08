import CryptoKit
import Foundation
import UserNotifications

/// Sends alerts based on a successful in-app WeatherCN fetch. It never requests
/// notification permission or starts a timer; no fetch while the app is closed.
@MainActor
enum LocalWeatherAlerts {
    struct Candidate {
        let identifier: String
        let title: String
        let source: String
        let detail: String
        var severity: String? = nil
        var expiresAt: Date? = nil
    }

    private static let enabledKey = "qingyu-local-alerts-enabled"
    private static let historyKey = "qingyu-local-alerts-delivered-v1"
    private static let requestPrefix = "qingyu-local-weather-"
    private static let defaultTTL: TimeInterval = 72 * 60 * 60
    private static var inFlight = Set<String>()

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static func deliver(_ alerts: [Candidate], cityName: String) async {
        guard enabled, !alerts.isEmpty, !Task.isCancelled else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized ||
                settings.authorizationStatus == .provisional ||
                settings.authorizationStatus == .ephemeral else { return }

        for alert in alerts {
            guard enabled, !Task.isCancelled else { return }
            let now = Date()
            guard let level = severeLevel(alert), !alert.identifier.isEmpty,
                  alert.expiresAt.map({ $0 > now }) ?? true else { continue }
            // Same underlying warning across adjacent cities is only shown once;
            // a warning upgraded orange → red can be delivered again.
            let key = SHA256.hash(data: Data((alert.identifier + "|" + level).utf8))
                .map { String(format: "%02x", $0) }.joined()
            guard history(after: now)[key] == nil, inFlight.insert(key).inserted else { continue }
            defer { inFlight.remove(key) }

            let content = UNMutableNotificationContent()
            let title = trimmed(alert.title, max: 85)
            content.title = title.isEmpty ? level + "色天气预警" : title
            content.subtitle = [trimmed(cityName,max:40),trimmed(alert.source,max:55)]
                .filter { !$0.isEmpty }.joined(separator:" · ")
            let body = trimmed(alert.detail, max: 170)
            content.body = body.isEmpty ? "请留意当地气象部门发布的官方预警。" : body
            content.sound = .default
            let request = UNNotificationRequest(identifier: requestPrefix + key, content: content, trigger: nil)
            do {
                try await center.add(request)
                let clock = Date()
                var remembered = history(after: clock)
                let expires = min(alert.expiresAt ?? clock.addingTimeInterval(defaultTTL), clock.addingTimeInterval(14 * 86_400))
                remembered[key] = expires.timeIntervalSince1970
                let limited = remembered.sorted { $0.value > $1.value }.prefix(256)
                UserDefaults.standard.set(Dictionary(uniqueKeysWithValues:limited.map { ($0.key, $0.value) }), forKey:historyKey)
            } catch {
                // No credentials, content, or alert identifier in logs.
                // Do not mark an unsuccessful request as delivered.
            }
        }
    }

    private static func severeLevel(_ alert: Candidate) -> String? {
        if let raw = alert.severity?.trimmingCharacters(in:.whitespacesAndNewlines).lowercased(), !raw.isEmpty {
            switch raw {
            case "red","红","红色","红色预警": return "红"
            case "orange","橙","橙色","橙色预警": return "橙"
            default: return nil
            }
        }
        // Only explicit severity in the warning name; never infer it from
        // article text or from weather conditions such as "暴雨".
        if alert.title.contains("红色预警") { return "红" }
        if alert.title.contains("橙色预警") { return "橙" }
        return nil
    }

    private static func history(after date: Date) -> [String:Double] {
        let d = UserDefaults.standard.dictionary(forKey: historyKey) as? [String:Double] ?? [:]
        return d.filter { $0.value.isFinite && $0.value > date.timeIntervalSince1970 }
    }

    private static func trimmed(_ value: String, max: Int) -> String {
        String(value.trimmingCharacters(in:.whitespacesAndNewlines).prefix(max))
    }
}

@MainActor
enum LocalNotificationTest {
    static let requestID = "qingyu-local-notification-test"
    static let defaultDelay = 5
    static let allowed = 1...60

    static func mayDeliver(_ status: UNAuthorizationStatus) -> Bool {
        status == .authorized || status == .provisional || status == .ephemeral
    }

    static func schedule(delay: Int = defaultDelay) async throws -> Date {
        let seconds = TimeInterval(min(max(delay, allowed.lowerBound), allowed.upperBound))
        let content = UNMutableNotificationContent()
        content.title = "晴屿天气 · 测试通知"
        content.body = "这是一条本地测试通知，不是气象预警。"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        let due = Date().addingTimeInterval(seconds)
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: requestID,
                                                                              content: content, trigger: trigger))
        return due
    }
}

extension WeatherAlert {
    var localCandidate: LocalWeatherAlerts.Candidate {
        .init(identifier: id, title: title, source: source, detail: detail, severity: severity, expiresAt: expiresAt)
    }
}
