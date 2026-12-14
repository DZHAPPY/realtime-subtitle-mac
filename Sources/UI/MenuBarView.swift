import SwiftUI
import AppKit

struct MenuBarView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            if state.isRunning {
                state.stop()
            } else {
                state.start()
            }
        } label: {
            Label(
                state.isRunning ? "停止字幕" : "开始字幕",
                systemImage: state.isRunning ? "stop.fill" : "play.fill"
            )
        }

        Button {
            state.toggleOverlay()
        } label: {
            Label(
                state.isOverlayVisible ? "隐藏悬浮字幕" : "显示悬浮字幕",
                systemImage: state.isOverlayVisible ? "eye.slash" : "eye"
            )
        }

        if state.settings.clickThrough {
            Button {
                state.settings.clickThrough = false
            } label: {
                Label("关闭鼠标穿透（恢复拖动）", systemImage: "cursorarrow.rays")
            }
        }

        Divider()

        Button {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        } label: {
            Label("设置…", systemImage: "gearshape")
        }

        Text(state.isRunning ? "正在聆听" : "已停止")

        Divider()

        Button {
            state.stop()
            NSApp.terminate(nil)
        } label: {
            Label("退出", systemImage: "power")
        }
        .keyboardShortcut("q")
    }
}
