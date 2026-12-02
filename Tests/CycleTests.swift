import Foundation

@main
struct CycleTests {
    static func main() {
        let origin: TimeInterval = 0

        for input in ["", "0", "-1", "2.5", "十"] {
            precondition(ReminderSettings.parse(minutes: input, message: "喝水") == nil)
        }
        precondition(ReminderSettings.parse(minutes: "1", message: " ") == nil)
        var settings = ReminderSettings.parse(minutes: " 2 ", message: " 喝水 ")!
        var cycle = ReminderCycle(settings: settings)
        precondition(cycle.menuReading(at: origin).description == "2分")
        cycle.start(at: origin)
        precondition(cycle.menuReading(at: origin).description == "2分")
        precondition(cycle.menuReading(at: 60).description == "60秒")
        precondition(cycle.menuReading(at: 61).description == "59秒")

        precondition(cycle.menuReading(at: 62).value == "58")
        precondition(cycle.menuReading(at: 119.9).value == "1")

        precondition(cycle.nextRefresh(at: 0.2) == 60)
        precondition(cycle.nextRefresh(at: 60) == 61)
        precondition(cycle.nextRefresh(at: 118.8) == 119)
        var late = cycle
        for boundary in [120, 240, 360] {
            precondition(late.advance(at: Double(boundary) + 0.7) != nil)
            precondition(late.phase == .running(until: Double(boundary + 120)))
        }
        // 睡前和唤醒时清醒时钟读数相同；再清醒 8 秒才到期。
        var slept = cycle
        precondition(slept.menuReading(at: 112).value == "8")
        precondition(slept.advance(at: 112) == nil)
        precondition(slept.nextRefresh(at: 112) == 113)
        precondition(slept.advance(at: 120) != nil)

        settings.message = "走走"
        cycle.save(settings, at: 80)
        precondition(cycle.advance(at: 119) == nil)
        precondition(cycle.advance(at: 120) == "走走")
        precondition(cycle.advance(at: 120) == nil)
        precondition(cycle.phase == .running(until: 240))
        cycle.pause(at: 130)
        precondition(cycle.nextRefresh(at: 131) == nil)
        precondition(cycle.menuReading(at: 1000).description == "已暂停 2分")
        precondition(cycle.advance(at: 1000) == nil)
        cycle.start(at: 1000)
        precondition(cycle.phase == .running(until: 1110))
        settings.minutes = 3
        cycle.save(settings, at: 1050)
        precondition(cycle.phase == .running(until: 1230))
        cycle.pause(at: 1060)
        settings.minutes = 4
        cycle.save(settings, at: 1100)
        precondition(cycle.phase == .paused(remaining: 240))
        cycle.start(at: 1200)
        precondition(cycle.advance(at: 9000) == "走走")
        precondition(cycle.advance(at: 9000) == nil)
        precondition(cycle.phase == .running(until: 9240))
        print("通过：输入校验、分钟显示、保存文案与间隔、暂停继续、到点循环、按清醒时间计时与延迟回调")
    }
}
