import Foundation

struct ReminderSettings: Equatable {
    var minutes: Int
    var message: String

    static let initial = ReminderSettings(minutes: 30, message: "喝水")

    static func parse(minutes: String, message: String) -> Self? {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let count = Int(minutes.trimmingCharacters(in: .whitespacesAndNewlines)),
              count > 0, !text.isEmpty else { return nil }
        return Self(minutes: count, message: text)
    }

    var duration: TimeInterval { Double(minutes) * 60 }
}

struct MenuReading: Equatable {
    let value: String
    var seconds = false
    var paused = false

    var digitCapacity = 2
    var description: String { (paused ? "已暂停 " : "") + value + (seconds ? "秒" : "分") }

    static func remaining(_ duration: TimeInterval, paused: Bool = false) -> Self {
        let seconds = max(0, ceil(duration))
        if seconds <= 60 { return Self(value: String(Int(seconds)), seconds: true, paused: paused) }
        return Self(value: String(format: "%.0f", ceil(seconds / 60)), paused: paused)
    }
}

struct ReminderCycle {
    enum Phase: Equatable {
        case idle
        case running(until: TimeInterval)
        case paused(remaining: TimeInterval)
    }

    private(set) var settings: ReminderSettings
    private(set) var phase = Phase.idle

    /// 只改文案时沿用当前进度；更改间隔后，从完整的新间隔起算。
    mutating func save(_ newSettings: ReminderSettings, at now: TimeInterval) {
        let intervalChanged = settings.minutes != newSettings.minutes
        settings = newSettings
        guard intervalChanged else { return }
        switch phase {
        case .idle: break
        case .running: phase = .running(until: now + settings.duration)
        case .paused: phase = .paused(remaining: settings.duration)
        }
    }

    mutating func start(at now: TimeInterval) {
        switch phase {
        case .running: return
        case .idle: phase = .running(until: now + settings.duration)
        case .paused(let remaining): phase = .running(until: now + remaining)
        }
    }

    mutating func pause(at now: TimeInterval) {
        guard case .running(let deadline) = phase else { return }
        phase = .paused(remaining: max(0, deadline - now))
    }

    /// 到点只发一次提醒。通常沿用原定节奏；若清醒期间错过多轮，只发一次。
    mutating func advance(at now: TimeInterval) -> String? {
        guard case .running(let deadline) = phase, deadline <= now else { return nil }
        let next = deadline + settings.duration
        phase = .running(until: next <= now ? now + settings.duration : next)
        return settings.message
    }

    /// 只在读数变化或到期时唤醒，下一次刷新与本轮截止时间对齐。
    func nextRefresh(at now: TimeInterval) -> TimeInterval? {
        guard case .running(let deadline) = phase else { return nil }
        let remaining = deadline - now
        guard remaining > 0 else { return now }
        let step: TimeInterval = remaining > 60 ? 60 : 1
        let fraction = remaining.truncatingRemainder(dividingBy: step)
        return now + (fraction == 0 ? step : fraction)
    }

    /// 待开始时显示设定时长；计时和暂停时都显示本轮剩余时间。
    func menuReading(at now: TimeInterval) -> MenuReading {
        var reading: MenuReading
        switch phase {
        case .idle: reading = MenuReading(value: String(settings.minutes))
        case .paused(let remaining): reading = .remaining(remaining, paused: true)
        case .running(let deadline): reading = .remaining(deadline - now)
        }
        reading.digitCapacity = max(2, String(settings.minutes).count)
        return reading
    }

}
