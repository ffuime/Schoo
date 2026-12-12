import SwiftUI
import SwiftData
import Observation
import UserNotifications

// MARK: - タブ

enum AppTab: Int, CaseIterable, Identifiable {
    case today, tasks, tests, subjects, search
    var id: Int { rawValue }

    var icon: String {
        switch self {
        case .today: return "HomeSmile2"
        case .tasks: return "Bookmark2"
        case .tests: return "PenNib"
        case .subjects: return "Book3"
        case .search: return "Search2"
        }
    }

    var title: String {
        switch self {
        case .today: return "今日"
        case .tasks: return "課題"
        case .tests: return "テスト"
        case .subjects: return "科目"
        case .search: return "検索"
        }
    }
}

@Observable
final class Router {
    var tab: AppTab = .today
    var showCapture = false
    var showSettings = false
}

// MARK: - トースト

@Observable
final class ToastCenter {
    var message: String?
    var actionTitle: String?
    var action: (() -> Void)?
    private var token = UUID()

    func show(_ message: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        let t = UUID()
        token = t
        withAnimation(.snappy) {
            self.message = message
            self.actionTitle = actionTitle
            self.action = action
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (action == nil ? 2.2 : 4)) { [weak self] in
            guard let self, self.token == t else { return }
            withAnimation(.snappy) { self.message = nil }
        }
    }

    func runAction() {
        action?()
        withAnimation(.snappy) { message = nil }
    }
}

// MARK: - 集中タイマー（カウントダウン）

@Observable
final class FocusTimer {
    var name = "集中タイマー"
    var total: TimeInterval = 25 * 60
    var running = false
    var endDate: Date?
    var pausedRemaining: TimeInterval = 25 * 60

    static let notificationID = "focus-timer"

    func remaining(at d: Date) -> TimeInterval {
        if running, let endDate { return max(0, endDate.timeIntervalSince(d)) }
        return pausedRemaining
    }

    func fraction(at d: Date) -> Double {
        total > 0 ? remaining(at: d) / total : 0
    }

    func start() {
        if pausedRemaining <= 0 { pausedRemaining = total }
        let end = Date().addingTimeInterval(pausedRemaining)
        endDate = end
        running = true
        Notifier.schedule(id: Self.notificationID, title: "時間になりました", body: "「\(name)」の時間が終わりました", at: end)
    }

    func pause() {
        pausedRemaining = remaining(at: .now)
        running = false
        endDate = nil
        Notifier.cancel([Self.notificationID])
    }

    func toggle() {
        if running {
            if remaining(at: .now) <= 0 { pausedRemaining = total; start() } else { pause() }
        } else {
            start()
        }
    }

    func set(minutes: Int) {
        total = TimeInterval(minutes * 60)
        pausedRemaining = total
        if running { start() }
    }

    func reset() {
        pausedRemaining = total
        if running { start() }
    }

    func start(name: String, minutes: Int) {
        self.name = name
        total = TimeInterval(max(1, minutes) * 60)
        pausedRemaining = total
        start()
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}

// MARK: - 通知

enum Notifier {
    static func schedule(id: String, title: String, body: String, at date: Date) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            guard ok else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    static func cancel(_ ids: [String]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }
}

/// 期限の通知（前日 20:00 と当日 7:00）をまとめて作り直す
enum Reminders {
    struct Item { let id: String; let title: String; let body: String; let date: Date }

    static func refresh(_ tasks: [TaskItem]) {
        let defaults = UserDefaults.standard
        let eve = defaults.object(forKey: "remindEve") as? Bool ?? true
        let morning = defaults.object(forKey: "remindMorning") as? Bool ?? true
        let now = Date()
        var items: [Item] = []
        for t in tasks where t.isOpen && !t.trashed {
            guard let due = t.due else { continue }
            let label = t.subject.map { "\($0.label)・" } ?? ""
            if eve {
                let d = D.at(D.add(-1, to: due), hour: 20)
                if d > now { items.append(Item(id: "due-\(t.uid)-eve", title: "明日が期限です", body: label + t.title, date: d)) }
            }
            if morning {
                let d = D.at(due, hour: 7)
                if d > now { items.append(Item(id: "due-\(t.uid)-day", title: "今日が期限です", body: label + t.title, date: d)) }
            }
        }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { reqs in
            center.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix("due-") })
            guard !items.isEmpty else { return }
            center.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                guard ok else { return }
                for i in items.prefix(60) {
                    let c = UNMutableNotificationContent()
                    c.title = i.title
                    c.body = i.body
                    c.sound = .default
                    let comps = D.cal.dateComponents([.year, .month, .day, .hour, .minute], from: i.date)
                    center.add(UNNotificationRequest(identifier: i.id, content: c,
                                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
                }
            }
        }
    }
}

// MARK: - 共通の操作

enum TaskActions {
    /// 提出済みにして、元に戻せるトーストを出す
    static func submit(_ t: TaskItem, toast: ToastCenter) {
        let prev = t.status
        withAnimation(.snappy) { t.status = .done }
        toast.show("「\(t.title)」を提出済みにしました", actionTitle: "元に戻す") {
            withAnimation(.snappy) { t.status = prev }
        }
    }

    static func trash(_ t: TaskItem, toast: ToastCenter) {
        withAnimation(.snappy) { t.trashed = true }
        toast.show("削除しました", actionTitle: "元に戻す") {
            withAnimation(.snappy) { t.trashed = false }
        }
    }

    static func postpone(_ t: TaskItem, days: Int, toast: ToastCenter) {
        let d = D.endOfDay(D.add(days))
        withAnimation(.snappy) { t.due = d }
        toast.show("\(D.mdw(d))に延期しました")
    }

    static func duplicate(_ t: TaskItem, context: ModelContext, toast: ToastCenter) {
        let n = TaskItem(title: t.title + "（コピー）", kind: t.kind, subject: t.subject, due: t.due, est: t.estMinutes)
        n.how = t.how
        n.place = t.place
        n.memo = t.memo
        n.repeatRule = t.repeatRule
        context.insert(n)
        for s in t.sortedSubtasks {
            let x = SubTask(title: s.title, order: s.order)
            context.insert(x)
            x.task = n
        }
        toast.show("複製しました")
    }
}
