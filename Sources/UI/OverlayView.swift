import SwiftUI

struct OverlayView: View {
    @EnvironmentObject private var state: AppState

    private var visibleRows: [SubtitleRow] {
        Array(state.rows.suffix(max(1, state.settings.maxRows)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                WindowDragHandle()
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 46, height: 5)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, minHeight: 14, maxHeight: 14)
            .help("拖动移动字幕")
            if visibleRows.isEmpty {
                HStack(spacing: 9) {
                    Circle()
                        .fill(state.isRunning ? Color.green : Color.gray)
                        .frame(width: 8, height: 8)
                    Text(state.isRunning ? "正在聆听…" : "字幕已停止")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.78))
                }
            } else {
                ForEach(Array(visibleRows.enumerated()), id: \.element.id) { index, row in
                    rowView(row, isLatest: index == visibleRows.count - 1)
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .frame(width: state.settings.overlayWidth, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black.opacity(state.settings.backgroundOpacity))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.38), radius: 18, x: 0, y: 8)
        .padding(18)
    }

    private func rowView(_ row: SubtitleRow, isLatest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if state.settings.showOriginal, !row.source.isEmpty {
                Text(row.source)
                    .font(.system(
                        size: state.settings.fontSize * 0.55,
                        weight: .regular,
                        design: .rounded
                    ))
                    .foregroundStyle(.white.opacity(isLatest ? 0.72 : 0.38))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(row.translation.isEmpty ? "…" : row.translation)
                    .font(.system(
                        size: state.settings.fontSize,
                        weight: .semibold,
                        design: .rounded
                    ))
                    .foregroundStyle(.white.opacity(isLatest ? 1.0 : 0.58))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)

                if row.isPolished {
                    Text("7B")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.cyan.opacity(0.9))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.cyan.opacity(0.13)))
                        .fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut(duration: 0.16), value: row.translation)
    }
}
