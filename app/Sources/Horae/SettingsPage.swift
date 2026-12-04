import AppKit
import SwiftUI

/// 设置：第一行进管理来源；然后是通知、登录时打开、软件更新；底部是版本号和“退出 Horae”。
struct SettingsPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject private var updater: Updater
    let navigate: (Page) -> Void
    @AppStorage(NotifyPolicy.key) private var notifyPolicy = NotifyPolicy.standard
    @State private var loginOn = LoginItem.isEnabled

    var body: some View {
        VStack(spacing: 0) {
            SubpageHeader(title: "设置") { navigate(.main) }
            VStack(spacing: 0) {
                Button { navigate(.sources(focus: nil)) } label: {
                    IconRow(icon: .stack, title: "管理来源", detail: "\(store.board().sources.count) 个来源") {
                        Icon.chevronRight.view(size: Theme.Metric.rowChevron).foregroundStyle(Theme.Palette.faint)
                    }
                }
                .buttonStyle(RowButtonStyle())
                Hairline()
                    .padding(.vertical, Theme.Space.separatorVertical)
                    .padding(.leading, Theme.Space.textIndent)
                    .padding(.trailing, Theme.Space.rowInset)
                IconRow(icon: .bell, title: "通知", detail: "何时发送系统通知") {
                    FlyoutButton(owner: "notify", items: notifyItems) {
                        PillLabel(text: notifyPolicy.label)
                    }
                    .buttonStyle(ControlButtonStyle(kind: .pill))
                }
                // 通知只由 app 发，app 不在运行就收不到失败提醒：说明写后果，由用户自己决定打开，不替用户打开。
                IconRow(icon: .power, title: "登录时打开", detail: "常驻菜单栏，失败时发通知") {
                    Toggle("登录时打开", isOn: Binding(get: { loginOn }, set: { on in
                        LoginItem.setEnabled(on)
                        // 注册可能失败（例如没有签名身份），开关以系统里的实际状态为准。
                        loginOn = LoginItem.isEnabled
                    }))
                    .toggleStyle(PaneSwitchStyle())
                    .labelsHidden()
                }
                // 版本号只在页脚写一次；按钮不叫“检查更新”，免得和更新来源混淆。
                IconRow(icon: .download, title: "软件更新", detail: "后台自动检查") {
                    Button("检查新版本") { updater.checkForUpdates() }
                        .buttonStyle(ControlButtonStyle())
                        .disabled(!updater.canCheck)
                }
            }
            .padding(.top, Theme.Space.settingsTop)
            .padding(.horizontal, Theme.Space.listInset)
            .padding(.bottom, Theme.Space.scrollBottom)
            PageFooter {
                Text("Horae \(updater.version)").monospacedDigit()
                Spacer(minLength: 0)
                Button("退出 Horae") { NSApp.terminate(nil) }
                    .buttonStyle(ControlButtonStyle())
            }
        }
    }

    private func notifyItems() -> [FlyoutItem] {
        NotifyPolicy.allCases.map { policy in
            FlyoutItem(title: policy.label, checked: policy == notifyPolicy) { notifyPolicy = policy }
        }
    }
}
