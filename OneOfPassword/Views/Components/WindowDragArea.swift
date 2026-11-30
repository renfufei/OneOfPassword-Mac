//
//  WindowDragArea.swift
//  OneOfPassword
//
//  「空白处按住拖动 = 移动整个窗口」
//
//  两块拼图：
//  1. `WindowBackgroundMovable`：把窗口的 `isMovableByWindowBackground` 打开，
//     系统自带的空白（非控件、非滚动视图）就能直接拖动窗口。
//  2. `windowDragArea()`：给**自绘**的空白挂原生 `WindowDragGesture`（macOS 15+）。
//
//  为什么不用「垫一个透明 NSView，在 mouseDown 里调 performDrag」那套：
//  实测 `contentView.hitTest()` 命中的始终是 NSHostingView，
//  背景里的 NSViewRepresentable 拿不到 mouseDown（而且它能被命中时又会挡住
//  SwiftUI 按钮 —— NSView 在图层之上，两头不讨好）。
//

import SwiftUI
import AppKit

// MARK: - 窗口背景可拖动

/// 挂在窗口级视图的 `.background` 上，打开 `isMovableByWindowBackground`。
/// 只影响「背景空白」：按钮、输入框、列表、滚动视图照旧自己处理鼠标事件。
struct WindowBackgroundMovable: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        // **必须 hitTest 透明**：这层铺满整个窗口，
        // 一旦它能被命中，下面的 SwiftUI 按钮就全点不动了。
        let view = PassthroughView(frame: .zero)
        // 视图上屏时才拿得到 window，推迟一拍再设
        DispatchQueue.main.async { view.window?.isMovableByWindowBackground = true }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        // 窗口可能换（全屏进出、重新打开主窗口），每次更新都补一次
        if let window = nsView.window, !window.isMovableByWindowBackground {
            window.isMovableByWindowBackground = true
        }
    }

    /// 永远不接收鼠标事件，只用来拿 window 引用
    private final class PassthroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

// MARK: - 自绘空白区的拖拽

extension View {
    /// 按住这一块可以拖动整个窗口。
    ///
    /// 用系统原生的 `WindowDragGesture`（macOS 15+）：它走 SwiftUI 自己的手势系统，
    /// 不依赖 NSView 命中，拖动时窗口自动跟随鼠标、跨屏也稳。
    /// macOS 13/14 没有这个 API，退化为不做任何事（那两版仍靠
    /// `WindowBackgroundMovable` 的窗口级开关）。
    ///
    /// `contentShape(Rectangle())` 是必需的：内容里只有图标和文字，
    /// 中间那些透明间隙默认不参与命中，不铺形状的话只有文字上能拖。
    @ViewBuilder
    func windowDragArea() -> some View {
        if #available(macOS 15.0, *) {
            contentShape(Rectangle()).gesture(WindowDragGesture())
        } else {
            self
        }
    }

    /// 垫在**背景层**的版本：整块区域都能拖动窗口，
    /// 但前面真正的按钮 / 输入框照旧优先接收点击（背景在手势之前不被命中）。
    /// 空状态、锁屏页这种「一大片空白 + 中间几个按钮」的页面用这个。
    func windowDragBackground() -> some View {
        background { Color.clear.windowDragArea() }
    }
}
