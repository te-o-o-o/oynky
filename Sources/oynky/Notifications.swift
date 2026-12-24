import AppKit
import OynkyCore
@preconcurrency import UserNotifications

/// Speaks only when a finding is new, at most once a day per finding, and all the new ones of a
/// minute in one notification. Once a week, the week before in a few lines. Silent under
/// `swift run`: notifications need a real .app (no bundle, no notification center).
extension MenuBar: UNUserNotificationCenterDelegate {
    static let toldKey = "told"
    static let weekKey = "weekTold"

    func setUpNotifications() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        // Only a notification about one app can offer to ignore it.
        let ignore = UNNotificationAction(identifier: "ignore", title: tr("Ignore this app", "Ignorer cette app"))
        center.setNotificationCategories([UNNotificationCategory(identifier: "app", actions: [ignore], intentIdentifiers: [])])
        center.requestAuthorization(options: [.alert]) { _, error in
            if let error { NSLog("oynky: notifications: \(error)") }
        }
    }

    func tell() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let now = Date()
        let news = Dictionary(findings(detailed: false).filter(\.notify).map { ($0.finding.id, $0.finding) }, uniquingKeysWith: { first, _ in first })
        var told = UserDefaults.standard.dictionary(forKey: Self.toldKey) as? [String: Date] ?? [:]
        let fresh = due(Array(news.keys), told: told, now: now).compactMap { news[$0] }.sorted { $0.id < $1.id }
        if let first = fresh.first {
            let content = UNMutableNotificationContent()
            content.threadIdentifier = "findings"
            if fresh.count == 1 {
                content.title = first.title
                content.body = first.tip
                content.categoryIdentifier = "app"
                content.userInfo = ["app": first.app]
            } else {
                content.title = tr("\(fresh.count) things worth a look", "\(fresh.count) choses à regarder")
                content.body = fresh.map(\.title).joined(separator: "\n")
            }
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "findings:\(now.timeIntervalSince1970)", content: content, trigger: nil))
            for finding in fresh { told[finding.id] = now }
        }
        // Forget what is long past, so the stored list stays small.
        UserDefaults.standard.set(told.filter { now.timeIntervalSince($0.value) < 7 * 86400 }, forKey: Self.toldKey)
        tellWeek(now: now)
    }

    /// The week before, once a week, from Monday 9:00: a Mac asleep on Monday hears it later.
    func tellWeek(now: Date) {
        let start = weekStart(now)
        guard now >= start + 9 * 3600, (UserDefaults.standard.object(forKey: Self.weekKey) as? Date).map({ $0 < start }) ?? true else { return }
        UserDefaults.standard.set(start, forKey: Self.weekKey)
        guard let text = describe(from: start - Self.week, to: start) else { return }
        let content = UNMutableNotificationContent()
        content.threadIdentifier = "week"
        content.title = tr("Your week", "Votre semaine")
        content.body = text.lines.joined(separator: "\n")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "week:\(start.timeIntervalSince1970)", content: content, trigger: nil))
    }

    /// "Ignore this app" ignores it; any other click opens the panel, where the findings are.
    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        let app = response.notification.request.content.userInfo["app"] as? String
        await MainActor.run {
            if action == "ignore", let app { setIgnored(app, true) } else if !popover.isShown { togglePanel() }
        }
    }
}
