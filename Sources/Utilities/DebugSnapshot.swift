import SwiftUI
import AppKit

/// Offscreen rendering used during development to check the layout without
/// needing Screen Recording permission. It is also useful as a quick preview:
/// launch the app with `--demo` to see sample subtitles.
@MainActor
enum DebugSnapshot {
    static func runIfRequested(state: AppState) {
        let arguments = CommandLine.arguments
        let wantsDemo = arguments.contains("--demo") || arguments.contains("--snapshot-ui")
        let wantsSnapshot = arguments.contains("--snapshot-ui")
        let wantsWindowSnapshot = arguments.contains("--snapshot-window")
        let wantsSimulation = arguments.contains("--simulate")
        let snapshotDelay = argumentValue(after: "--snapshot-after", in: arguments).flatMap(Double.init)

        if wantsDemo {
            state.loadDemoRows()
            state.showOverlay()
        }
        if wantsSimulation {
            state.showOverlay()
            state.debugSetStatus("模拟输入")
            let lines = [
                "Last one, take your",
                "Last one, take your time.",
                "I don't mind being assigned other",
                "I don't mind being assigned other work.",
                "You can go somewhere else now."
            ]
            for (index, line) in lines.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 + Double(index) * 0.9) {
                    state.debugSimulateSpeech(line, isFinal: line.hasSuffix("."))
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 24) {
                captureWindows()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    NSApp.terminate(nil)
                }
            }
            return
        }

        if let snapshotDelay {
            DispatchQueue.main.asyncAfter(deadline: .now() + snapshotDelay) {
                captureWindows()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    NSApp.terminate(nil)
                }
            }
            return
        }

        if wantsWindowSnapshot {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                captureWindows()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    NSApp.terminate(nil)
                }
            }
            return
        }

        guard wantsSnapshot else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            let mainSize = CGSize(width: 780, height: 920)
            render(
                ContentView()
                    .environmentObject(state)
                    .frame(width: mainSize.width, height: mainSize.height),
                size: mainSize,
                to: URL(fileURLWithPath: "/tmp/realtime-subtitle-main.png")
            )

            let overlaySize = CGSize(width: state.settings.overlayWidth + 36, height: 280)
            render(
                OverlayView()
                    .environmentObject(state)
                    .frame(width: overlaySize.width, height: overlaySize.height),
                size: overlaySize,
                to: URL(fileURLWithPath: "/tmp/realtime-subtitle-overlay.png")
            )

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NSApp.terminate(nil)
            }
        }
    }

    private static func argumentValue(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private static func captureWindows() {
        var index = 0
        for window in NSApp.windows {
            guard window.isVisible, let view = window.contentView, view.bounds.width > 10 else { continue }
            if window.title == "Realtime Subtitle Mac" {
                window.setContentSize(NSSize(width: 800, height: 1000))
                window.center()
            }
            view.layoutSubtreeIfNeeded()
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else { continue }
            let name = "realtime-subtitle-window-\(index).png"
            let url = URL(fileURLWithPath: "/tmp/\(name)")
            do {
                try png.write(to: url)
                NSLog("Window snapshot written: \(url.path) size=\(view.bounds.size)")
            } catch {
                NSLog("Window snapshot failed: \(error)")
            }
            index += 1
        }
    }

    private static func render<V: View>(_ view: V, size: CGSize, to url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(size)
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            NSLog("Snapshot render failed for \(url.lastPathComponent)")
            return
        }
        do {
            try png.write(to: url)
            NSLog("Snapshot written: \(url.path)")
        } catch {
            NSLog("Snapshot write failed: \(error)")
        }
    }
}
