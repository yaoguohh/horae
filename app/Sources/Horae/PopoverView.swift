import AppKit
import SwiftUI

/// 弹窗里的页面。日志、设置、管理来源都在同一个弹窗里换页，左上角返回来的那一页。
enum Page: Equatable {
    case main
    /// focus：打开时滚到并展开的那条记录（LogEntry.id）。
    case log(focus: String?)
    case settings
    /// focus：打开时滚到并标出的来源。
    case sources(focus: String?)

    /// 同一页，不论定位到哪一条。
    fileprivate func sameKind(as other: Page) -> Bool {
        switch (self, other) {
        case (.main, .main), (.log, .log), (.settings, .settings), (.sources, .sources): true
        default: false
        }
    }
}

/// 弹窗里走过的页面，最底下是主弹窗。返回与 Esc 各退一格，回到来的那一页：管理来源从设置进就回设置，
/// 从来源行的“修改周期”进就回主弹窗。
struct PageStack: Equatable {
    private(set) var pages: [Page] = [.main]

    /// 点通知打开弹窗时直接落在 landing，返回回主弹窗。
    init(landing: Page? = nil) {
        if let landing { push(landing) }
    }

    var current: Page { pages[pages.count - 1] }

    var canGoBack: Bool { pages.count > 1 }

    /// 进一页。走过的页面（定位不同也算同一页）不叠第二层：退回到它，换成新的定位。页面之间互相跳也不会越叠越深。
    mutating func push(_ page: Page) {
        if let i = pages.firstIndex(where: { $0.sameKind(as: page) }) { pages.removeSubrange(i...) }
        pages.append(page)
    }

    /// 退一格；已在主弹窗时不动。
    mutating func pop() {
        if canGoBack { pages.removeLast() }
    }
}

/// 菜单栏弹窗：宽 344，高度随内容。主弹窗是来源表，次级页是运行日志、设置与管理来源。
struct PopoverView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @FocusState private var escFocused: Bool
    @StateObject private var flyouts = FlyoutModel()
    @State private var stack = PageStack()
    /// 当前页面内容的高度，窗口按它收放。
    @State private var contentHeight: CGFloat = 0
    /// 弹窗正显示着：点通知时已开着就立刻换页，没开着等出现时再换（出现时会先回到主弹窗）。
    @State private var visible = false

    var body: some View {
        content
            .padding(.bottom, Theme.Space.panelBottom)
            .frame(width: Theme.Metric.popoverWidth)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .coordinateSpace(name: FlyoutLayer.space)
            .overlay { FlyoutLayer() }
            // ⌘, 在每一页都进设置，所以挂在弹窗这一层，不挂在主弹窗的齿轮上。
            .background { SettingsShortcut(action: openSettings) }
            // 窗口还没收回时内容贴顶，底色铺满整个窗口。
            .frame(maxHeight: .infinity, alignment: .top)
            .background { PanelBackground() }
            .background { WindowHeightFitter(height: contentHeight) }
            .environmentObject(flyouts)
            // MenuBarExtra(.window) 不像 NSMenu 那样按 esc 自动关闭; onExitCommand 接住 cancel(esc)。
            // onExitCommand 仅在视图获焦时触发(否则系统 ding), 故 focusable + onAppear 主动取焦;
            // focusEffectDisabled 去掉焦点环。dismiss 在 MenuBarExtra 内即关闭整个弹窗。
            .focusable()
            .focusEffectDisabled()
            .focused($escFocused)
            .onAppear {
                visible = true
                escFocused = true
                stack = PageStack(landing: store.takeLanding())
                flyouts.close()
                store.popoverOpened()
            }
            .onDisappear { visible = false }
            .onChange(of: store.landing) { _, landing in
                guard visible, landing != nil, let next = store.takeLanding() else { return }
                navigate(next)
            }
            .onExitCommand {
                // 先关弹出菜单，再从次级页退回来的那一页，主弹窗时关闭。
                if flyouts.open != nil {
                    flyouts.close()
                } else if stack.canGoBack {
                    back()
                } else {
                    dismiss()
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch stack.current {
        case .main: MainPage(navigate: navigate)
        // 换了要定位的记录就重建日志页：已在日志页时点通知的“查看日志”也会滚到那一条。
        case let .log(focus): LogPage(focus: focus, back: back).id(focus)
        case .settings: SettingsPage(navigate: navigate, back: back)
        case let .sources(focus): SourcesPage(focus: focus, back: back)
        }
    }

    private func navigate(_ next: Page) {
        flyouts.close()
        stack.push(next)
    }

    private func back() {
        flyouts.close()
        stack.pop()
    }

    /// 已在设置页时什么也不做；在别的页面上进设置，走过设置的就退回到它（见 PageStack.push）。
    private func openSettings() {
        guard stack.current != .settings else { return }
        navigate(.settings)
    }
}

/// 只为接住 ⌘, 的按钮：看不见、不占地方、点不到，读屏也跳过它。
private struct SettingsShortcut: View {
    let action: () -> Void

    var body: some View {
        Button("设置", action: action)
            .keyboardShortcut(",", modifiers: .command)
            .frame(width: 0, height: 0)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// MenuBarExtra 的窗口只随内容长高，不随内容变矮（换到更矮的页面时窗口留在原高度）。
/// 这里在内容高度变化后把窗口的内容区收成内容的高度，顶边不动，弹窗仍挂在菜单栏下面。
private struct WindowHeightFitter: NSViewRepresentable {
    let height: CGFloat

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let height = height
        DispatchQueue.main.async {
            guard height > 0, let window = view.window else { return }
            let frame = window.frame
            let content = window.contentRect(forFrameRect: frame)
            guard abs(content.height - height) > Theme.Metric.hairline else { return }
            var fitted = window.frameRect(forContentRect: NSRect(x: content.minX, y: content.minY, width: content.width, height: height))
            fitted.origin.y = frame.maxY - fitted.height
            window.setFrame(fitted, display: true)
        }
    }
}

/// 弹窗底：系统的弹出材质，上面压一层 panel，只透出少量模糊后的桌面。浅色与深色跟随系统。
private struct PanelBackground: View {
    var body: some View {
        ZStack {
            VisualEffectMaterial()
            Theme.Palette.panel
        }
        .ignoresSafeArea()
    }
}

private struct VisualEffectMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
