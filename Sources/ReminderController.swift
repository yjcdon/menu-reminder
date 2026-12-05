import AppKit
import Combine
import UserNotifications

final class BannerDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}

@MainActor
final class ReminderController: ObservableObject {
    @Published private(set) var cycle: ReminderCycle
    @Published var draftMinutes: String
    @Published var draftMessage: String
    @Published private(set) var reading: MenuReading
    @Published private(set) var requesting = false
    @Published private(set) var permissionDenied = false
    @Published private(set) var errorText: String?

    private let center = UNUserNotificationCenter.current()
    private let delegate = BannerDelegate()
    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private let defaults = UserDefaults.standard

    /// 用 Mac 的清醒秒数衡量提醒间隔，休眠和调整系统时间都不会改变剩余时长。
    private static var awakeTime: TimeInterval {
        Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000
    }

    init() {
        Self.migrateLegacySettingsIfNeeded(into: defaults)
        let saved = ReminderSettings.parse(minutes: String(defaults.integer(forKey: "minutes")),
                                           message: defaults.string(forKey: "message") ?? "")
        let settings = saved ?? .initial
        let initialCycle = ReminderCycle(settings: settings)
        cycle = initialCycle
        draftMinutes = String(settings.minutes)
        draftMessage = settings.message
        reading = initialCycle.menuReading(at: Self.awakeTime)
        center.delegate = delegate
        let events = NSWorkspace.shared.notificationCenter
        events.addObserver(self, selector: #selector(willSleep(_:)), name: NSWorkspace.willSleepNotification, object: nil)
        events.addObserver(self, selector: #selector(didWake(_:)), name: NSWorkspace.didWakeNotification, object: nil)
    }

    /// 更换应用标识后的首次启动沿用原设置；新标识已有设置时不再覆盖。
    private static func migrateLegacySettingsIfNeeded(into defaults: UserDefaults) {
        guard defaults.object(forKey: "minutes") == nil,
              defaults.object(forKey: "message") == nil else { return }
        guard let legacy = UserDefaults(suiteName: "local.menureminder.app"),
              legacy.object(forKey: "minutes") != nil else { return }
        defaults.set(legacy.integer(forKey: "minutes"), forKey: "minutes")
        defaults.set(legacy.string(forKey: "message") ?? "", forKey: "message")
    }

    func refreshPermission() async {
        permissionDenied = await center.notificationSettings().authorizationStatus == .denied
    }

    func save(_ settings: ReminderSettings) {
        deliverIfDue(at: Self.awakeTime)
        cycle.save(settings, at: Self.awakeTime)
        defaults.set(settings.minutes, forKey: "minutes")
        defaults.set(settings.message, forKey: "message")
        refreshAndSchedule()
    }

    /// 用户主动开始或继续时确认通知权限，成功启动本轮计时后返回 true。
    func start(_ settings: ReminderSettings) async -> Bool {
        guard !requesting else { return false }
        requesting = true
        defer { requesting = false }
        save(settings)
        errorText = nil
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                permissionDenied = true
                return false
            }
            permissionDenied = false
        } catch {
            errorText = "申请通知权限失败，请重试。"
            return false
        }
        cycle.start(at: Self.awakeTime)
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                            reason: "按设定的间隔发送提醒")
        }
        refreshAndSchedule()
        return true
    }

    func pause() {
        deliverIfDue(at: Self.awakeTime)
        cycle.pause(at: Self.awakeTime)
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        refreshAndSchedule()
    }

    @objc private func willSleep(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
    }

    @objc private func didWake(_ notification: Notification) {
        deliverIfDue(at: Self.awakeTime)
        refreshAndSchedule()
    }

    /// 当前读数与下一次唤醒使用同一个时间点，避免跨过显示边界。
    private func refreshAndSchedule() {
        timer?.invalidate()
        timer = nil
        let now = Self.awakeTime
        let value = cycle.menuReading(at: now)
        if value != reading { reading = value }
        guard let next = cycle.nextRefresh(at: now) else { return }
        let clock = Timer(fire: Date(timeIntervalSinceNow: max(0, next - now)), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.deliverIfDue(at: Self.awakeTime)
                self?.refreshAndSchedule()
            }
        }
        timer = clock
        RunLoop.main.add(clock, forMode: .common)
    }

    private func deliverIfDue(at now: TimeInterval) {
        if case .running(let deadline) = cycle.phase, now >= deadline,
           let message = cycle.advance(at: now) {
            let content = UNMutableNotificationContent()
            content.title = "提醒"
            content.body = message
            content.sound = .default
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            Task {
                do {
                    try await center.add(request)
                    errorText = nil
                } catch {
                    await refreshPermission()
                    errorText = permissionDenied ? nil : "本次通知发送失败，下一轮将自动重试。"
                }
            }
        }
    }
}
