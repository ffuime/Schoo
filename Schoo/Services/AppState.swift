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
    var showTimer = false
    /// 選択中のタブをもう一度押した回数（トップへ戻す合図）
    var reselect: [AppTab: Int] = [:]
    /// タブごとに、いま何画面ぶん奥へ進んでいるか（0 なら一覧）
    var depth: [AppTab: Int] = [:]
    var atRoot: Bool { (depth[tab] ?? 0) == 0 }

    func select(_ t: AppTab) {
        if tab == t {
            reselect[t, default: 0] += 1
        } else {
            tab = t
        }
    }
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
    var name = UserDefaults.standard.string(forKey: "timer.name") ?? "集中タイマー"
    var subjectName = ""
    var total: TimeInterval = FocusTimer.defaultTotal
    var running = false
    var endDate: Date?
    var pausedRemaining: TimeInterval = FocusTimer.defaultTotal
    /// 走り出したときの残り（勉強時間の記録に使う）
    @ObservationIgnored private var segmentStart: (date: Date, remaining: TimeInterval)?
    /// 勉強した分を記録する（RootView で SwiftData に書く）
    @ObservationIgnored var onLog: ((_ title: String, _ subject: String, _ start: Date, _ minutes: Int) -> Void)?

    static let notificationID = "focus-timer"
    static var defaultTotal: TimeInterval {
        let m = UserDefaults.standard.integer(forKey: "timer.defaultMinutes")
        return TimeInterval((m == 0 ? 25 : m) * 60)
    }

    func remaining(at d: Date) -> TimeInterval {
        if running, let endDate { return max(0, endDate.timeIntervalSince(d)) }
        return pausedRemaining
    }

    func fraction(at d: Date) -> Double {
        total > 0 ? min(1, remaining(at: d) / total) : 0
    }

    func start() {
        if pausedRemaining <= 0 { pausedRemaining = total }
        let end = Date().addingTimeInterval(pausedRemaining)
        endDate = end
        running = true
        segmentStart = (Date(), pausedRemaining)
        Notifier.schedule(id: Self.notificationID, title: "時間になりました", body: "「\(name)」の時間が終わりました", at: end)
    }

    func pause() {
        let left = remaining(at: .now)
        log(until: left)
        pausedRemaining = left
        running = false
        endDate = nil
        Notifier.cancel([Self.notificationID])
    }

    func toggle() {
        if running {
            if remaining(at: .now) <= 0 { finish(); pausedRemaining = total; start() } else { pause() }
        } else {
            start()
        }
    }

    /// 0 になったときに呼ぶ
    func finish() {
        guard running else { return }
        log(until: 0)
        running = false
        endDate = nil
        pausedRemaining = 0
    }

    /// 走った分を記録する
    private func log(until left: TimeInterval) {
        guard let seg = segmentStart else { return }
        segmentStart = nil
        let minutes = Int(((seg.remaining - left) / 60).rounded())
        if minutes >= 1 { onLog?(name, subjectName, seg.date, minutes) }
    }

    func set(minutes: Int) {
        let wasRunning = running
        if running { pause() }
        total = TimeInterval(minutes * 60)
        pausedRemaining = total
        if wasRunning { start() }
    }

    /// 残り時間を変える（シークバー）
    func seek(to left: TimeInterval) {
        let wasRunning = running
        if running { pause() }
        pausedRemaining = max(0, min(total, left))
        if wasRunning && pausedRemaining > 0 { start() }
    }

    /// 残りを足す（必要なら全体も伸ばす）
    func add(minutes: Int) {
        let wasRunning = running
        let left = remaining(at: .now)
        if running { pause() }
        let n = (wasRunning || left > 0 ? left : 0) + TimeInterval(minutes * 60)
        if n > total { total = n }
        pausedRemaining = n
        if wasRunning { start() }
    }

    func reset() {
        let wasRunning = running
        if running { pause() }
        pausedRemaining = total
        if wasRunning { start() }
    }

    func start(name: String, subject: String = "", minutes: Int) {
        if running { pause() }
        self.name = name
        subjectName = subject
        total = TimeInterval(max(1, minutes) * 60)
        pausedRemaining = total
        start()
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        if s >= 3600 { return "\(s / 3600):" + String(format: "%02d:%02d", s / 60 % 60, s % 60) }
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
        let eveMin = defaults.object(forKey: "remindEveMin") as? Int ?? 20 * 60
        let morningMin = defaults.object(forKey: "remindMorningMin") as? Int ?? 7 * 60
        let now = Date()
        var items: [Item] = []
        for t in tasks where t.isOpen && !t.trashed {
            guard let due = t.due else { continue }
            let label = t.subject.map { "\($0.label)・" } ?? ""
            if eve {
                let d = D.at(D.add(-1, to: due), hour: eveMin / 60, minute: eveMin % 60)
                if d > now { items.append(Item(id: "due-\(t.uid)-eve", title: "明日が期限です", body: label + t.title, date: d)) }
            }
            if morning {
                let d = D.at(due, hour: morningMin / 60, minute: morningMin % 60)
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
    static func submit(_ t: TaskItem, toast: ToastCenter, context: ModelContext? = nil) {
        let prev = t.status
        withAnimation(.snappy) { t.status = .done }
        // 繰り返す課題は次の回を作る
        var next: TaskItem?
        if let context, t.rule != .none, let due = t.due, let nd = t.rule.next(after: due) {
            let n = TaskItem(title: t.title, kind: t.kind, subject: t.subject, due: nd, est: t.estMinutes)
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
            next = n
        }
        let msg = next.map { "提出済みにしました。次は\(D.mdw($0.due ?? .now))" } ?? "「\(t.title)」を提出済みにしました"
        toast.show(msg, actionTitle: "元に戻す") {
            withAnimation(.snappy) {
                t.status = prev
                if let next, let context { context.delete(next) }
            }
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
