import Combine
import SwiftUI

@main
struct MenuReminderApp: App {
    @NSApplicationDelegateAdaptor(StatusBarController.self) private var statusBar

    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class StatusBarController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let controller = ReminderController()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var readingSubscription: AnyCancellable?

    /// 用一枚自适应宽度的计时器图标显示分钟数，并为辅助功能提供完整读法。
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = item.button else { return }
        button.wantsLayer = true
        button.title = ""
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(togglePanel)
        readingSubscription = controller.$reading.sink { [weak button] reading in
            button?.image = Self.alarmIcon(for: reading)
            button?.toolTip = reading.description
            button?.setAccessibilityLabel("提醒，" + reading.description)
        }
        popover.delegate = self
        popover.behavior = .transient
        let panel = ReminderPanel(controller: controller) { [weak popover] in
            popover?.performClose(nil)
        }
        let host = NSHostingController(rootView: panel)
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
    }

    /// 双铃表盘内显示分钟和暂停标记，模板图像跟随系统菜单栏前景色。
    private static func alarmIcon(for reading: MenuReading) -> NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor.black
        ]
        let digits = NSAttributedString(string: reading.value, attributes: attributes)
        let reserved = String(repeating: "0", count: reading.digitCapacity) as NSString
        let dialTextWidth = ceil(reserved.size(withAttributes: attributes).width)
        let textSize = digits.size()
        let pauseWidth: CGFloat = reading.paused ? 7 : 0
        let size = NSSize(width: max(21, dialTextWidth + 10 + pauseWidth), height: 21)
        let canvas = NSSize(width: size.width + 4, height: 22)
        let image = NSImage(size: canvas, flipped: false) { _ in
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            let position = NSAffineTransform()
            position.translateX(by: 2, yBy: 0.5)
            position.concat()
            let bounds = NSRect(origin: .zero, size: size)
            let dial = NSRect(x: 1.75, y: 2.4, width: bounds.width - 3.5, height: 14.75)
            let outline = NSBezierPath(roundedRect: dial, xRadius: 7.5, yRadius: 7.5)
            outline.lineWidth = 1.35
            NSColor.black.setStroke()
            NSColor.black.setFill()
            outline.stroke()

            // 两个铃盖及支脚分列两端，为中间的数字留足宽度。
            for right in [false, true] {
                func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                    NSPoint(x: right ? bounds.width - x : x, y: y)
                }
                let bell = NSBezierPath()
                bell.move(to: point(0.6, 14.7))
                bell.curve(to: point(8.8, 19.3), controlPoint1: point(0.3, 19.6), controlPoint2: point(4.7, 21.8))
                bell.close()
                bell.lineWidth = 1.15
                bell.lineJoinStyle = .round
                bell.stroke()

                let foot = NSBezierPath()
                foot.move(to: point(5.6, 3.8))
                foot.line(to: point(3.8, 0.9))
                foot.lineWidth = 1.6
                foot.lineCapStyle = .round
                foot.stroke()
            }
            let left = (bounds.width - textSize.width - pauseWidth) / 2
            if reading.paused {
                NSColor.black.setFill()
                for x in [left, left + 3] {
                    NSBezierPath(rect: NSRect(x: x, y: dial.midY - 3, width: 1.5, height: 6)).fill()
                }
            }
            digits.draw(at: NSPoint(x: left + pauseWidth, y: dial.midY - textSize.height / 2))
            return true
        }
        image.isTemplate = true
        return image
    }

    func popoverWillShow(_ notification: Notification) { shake() }
    func popoverWillClose(_ notification: Notification) { shake() }

    /// 面板开合时轻晃图标；快速连续操作时由最新一次动作接管。
    private func shake() {
        guard let layer = item.button?.layer else { return }
        layer.removeAnimation(forKey: "shake")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let dx = layer.bounds.width * (0.5 - layer.anchorPoint.x)
        let dy = layer.bounds.height * (0.5 - layer.anchorPoint.y)
        let animation = CAKeyframeAnimation(keyPath: "transform")
        animation.values = [0, -2, -5, -3, 0, 3, 5, 2, 0, -1, 0].map { angle in
            var transform = CATransform3DMakeTranslation(dx, dy, 0)
            transform = CATransform3DRotate(transform, CGFloat(angle) * .pi / 180, 0, 0, 1)
            return NSValue(caTransform3D: CATransform3DTranslate(transform, -dx, -dy, 0))
        }
        animation.duration = 0.24
        layer.add(animation, forKey: "shake")
    }

    @objc private func togglePanel() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPanel()
        }
    }

    /// 系统重新打开应用时保持菜单栏模式，设置面板由闹钟按钮打开。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        false
    }

    private func showPanel() {
        guard let button = item.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        Task { await controller.refreshPermission() }
    }
}

struct ReminderPanel: View {
    @ObservedObject var controller: ReminderController
    let closePanel: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    private var settings: ReminderSettings? {
        ReminderSettings.parse(minutes: controller.draftMinutes, message: controller.draftMessage)
    }

    private var running: Bool {
        if case .running = controller.cycle.phase { return true }
        return false
    }

    private var submissionSettings: ReminderSettings? {
        guard let settings, !controller.requesting,
              !running || settings != controller.cycle.settings else { return nil }
        return settings
    }

    /// 回车确认有效设置后收起面板；开始或继续计时时先等待通知授权结果。
    private func submit(closeAfterward: Bool) {
        guard let settings, !controller.requesting else { return }
        if running {
            if settings != controller.cycle.settings { controller.save(settings) }
            if closeAfterward { closePanel() }
        } else {
            Task {
                let started = await controller.start(settings)
                if started && closeAfterward { closePanel() }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("提醒").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("提醒间隔")
                    HStack {
                        TextField("30", text: $controller.draftMinutes)
                            .accessibilityLabel("提醒间隔（分钟）")
                            .frame(width: 72)
                        Text("分钟")
                    }
                }
                GridRow {
                    Text("提醒内容")
                    TextField("喝水", text: $controller.draftMessage)
                        .accessibilityLabel("提醒内容")
                }
            }
            .disabled(controller.requesting)
            .onSubmit { submit(closeAfterward: true) }

            if settings == nil {
                Text("请输入正整数分钟和提醒内容。").font(.callout)
            }
            if controller.permissionDenied {
                Text("允许通知后即可开始接收提醒。").font(.callout)
                Button("打开通知设置") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            if let error = controller.errorText {
                Text(error).font(.callout)
            }
            Divider()
            HStack {
                Spacer()
                if running {
                    Button("暂停") { controller.pause() }
                }
                Button(running ? "保存" : startTitle) {
                    submit(closeAfterward: NSApp.currentEvent?.type == .keyDown)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(submissionSettings == nil)
            }
        }
        .padding(16)
        .frame(width: 304)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await controller.refreshPermission() } }
        }
    }

    private var startTitle: String {
        if controller.requesting { return "正在检查权限…" }
        if case .paused = controller.cycle.phase { return "继续" }
        return "开始"
    }
}
