# Menu Reminder

Menu Reminder 是一款 macOS 菜单栏循环提醒工具。设好间隔和提醒内容，菜单栏的小闹钟就会显示离下次提醒还有多久。到点后，Mac 会发出系统通知，并自动开始下一轮。默认是每 30 分钟提醒一次「喝水」，也可以改成起身走走或让眼睛休息。

**[下载最新版](https://github.com/yjcdon/menu-reminder/releases/latest)** · 适用于搭载 Apple 芯片、运行 macOS 15 或更高版本的 Mac。

## 安装和使用

1. 在发布页下载名称含 `arm64` 的 ZIP，解压后将 `Menu Reminder.app` 拖入「应用程序」并打开。
2. 点击菜单栏里的双铃闹钟，填入提醒间隔（正整数分钟）和提醒内容，点击「开始」。首次开始时，请允许发送通知。
3. 直接看表盘里的数字即可查看剩余分钟数。进入最后一分钟后，数字按秒更新。点击闹钟可随时暂停、继续或修改提醒。回车确认成功后，面板自动收起。

发布包使用临时签名，未经 Apple 公证。如果 macOS 在首次打开时提示无法验证开发者，请确认安装包来自本仓库的发布页，再到「系统设置 → 隐私与安全性」允许打开。

## 计时如何工作

| 你做的事 | 提醒如何变化 |
| --- | --- |
| 修改提醒内容后按回车或点「保存」 | 当前倒计时继续，下次通知使用新内容。 |
| 修改间隔后保存 | 从新的完整间隔开始计时。 |
| 点「暂停」，稍后点「继续」 | 表盘显示暂停标记，继续时接着剩余时间倒数。 |
| 合盖让 Mac 进入睡眠 | 睡眠时间不计入间隔，唤醒后接着倒数。 |
| 退出后重新打开 | 保留上次的间隔和内容，点「开始」重新计时。 |

全屏时计时仍会继续。通知横幅和声音遵循 macOS 的通知设置和专注模式。如果之前拒绝了通知权限，可在提醒面板点击「打开通知设置」。

## 从源码构建

在装有 Swift 6 编译器和 macOS SDK 的 Apple 芯片 Mac 上，于仓库根目录执行：

```sh
make test
make app
open "build/Menu Reminder.app"
```

计时规则位于 [ReminderCycle.swift](Sources/ReminderCycle.swift)，包括每轮的截止时间、暂停时的剩余时间和菜单栏读数。[ReminderController.swift](Sources/ReminderController.swift) 使用 Mac 的清醒时间驱动计时，负责发送系统通知和保存本机设置。[MenuReminderApp.swift](Sources/MenuReminderApp.swift) 使用 AppKit 绘制菜单栏图标，以 SwiftUI 呈现设置面板。

[产品方案](docs/Menu%20Reminder/产品方案.md) · [版本记录](docs/versions/README.md)
