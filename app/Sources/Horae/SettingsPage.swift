import AppKit
import SwiftUI

/// 设置：第一行进管理来源；空一段，是通知和登录时打开；页脚是版本号、“检查新版本”和“退出 Horae”。
struct SettingsPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject private var updater: Updater
    let navigate: (Page) -> Void
    let back: () -> Void
    @AppStorage(NotifyPolicy.key) private var notifyPolicy = NotifyPolicy.standard
    @State private var loginOn = LoginItem.isEnabled

    var body: some View {
        VStack(spacing: 0) {
            SubpageHeader(title: "设置", back: back)
            VStack(spacing: 0) {
                Button { navigate(.sources(focus: nil)) } label: {
                    IconRow(icon: .stack, title: "管理来源", detail: store.board().sourcesSummary) {
                        Icon.chevronRight.view(size: Theme.Metric.rowChevron).foregroundStyle(Theme.Palette.faint)
                    }
                }
                .buttonStyle(RowButtonStyle())
                // 管理来源是进下一页的入口，和下面的设置靠留白和行尾箭头分开，不画线。
                .padding(.bottom, Theme.Space.sectionTop)
                if notifyPolicy.blockedBySystem(systemOff: store.notificationsOff) {
                    // 系统设置里关了通知，选哪一档都收不到：下拉换成去系统设置打开的按钮，带引导过去。
                    IconRow(icon: .bell, title: "通知", detail: "系统设置里已关闭，收不到通知") {
                        Button("打开系统设置") { store.openGuide(.notifications) }
                            .buttonStyle(ControlButtonStyle())
                    }
                } else {
                    // 档位已经写在下拉里，说明写它管不到的：通知只由 app 发。
                    IconRow(icon: .bell, title: "通知", detail: "退出 Horae 后不再提醒") {
                        FlyoutButton(owner: "notify", items: notifyItems) {
                            PillLabel(text: notifyPolicy.label)
                        }
                        .buttonStyle(ControlButtonStyle(kind: .pill))
                    }
                }
                // 通知只由 app 发，app 不在运行就收不到提醒：说明随通知设置写后果，由用户自己决定打开，不替用户打开。
                IconRow(icon: .power, title: "登录时打开", detail: notifyPolicy.loginNote) {
                    Toggle("登录时打开", isOn: Binding(get: { loginOn }, set: { on in
                        LoginItem.setEnabled(on)
                        // 注册可能失败（例如没有签名身份），开关以系统里的实际状态为准。
                        loginOn = LoginItem.isEnabled
                    }))
                    .toggleStyle(PaneSwitchStyle())
                    .labelsHidden()
                }
            }
            .padding(.top, Theme.Space.settingsTop)
            .padding(.horizontal, Theme.Space.listInset)
            .padding(.bottom, Theme.Space.scrollBottom)
            PageFooter {
                Text("Horae \(updater.version)").monospacedDigit()
                Spacer(minLength: 0)
                // 后台本来就自动检查，手动检查很少用，挨着版本号放在页脚。按钮不叫“检查更新”，免得和更新来源混淆。
                HStack(spacing: Theme.Space.actionsGap) {
                    Button("检查新版本") { updater.checkForUpdates() }
                        .disabled(!updater.canCheck)
                    Button("退出 Horae") { NSApp.terminate(nil) }
                }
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
