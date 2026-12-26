import SwiftUI

/// 单条录音：播放/暂停按钮、日期与时长，播放中显示可拖动进度条。
struct RecordingRowView: View {
    @ObservedObject var viewModel: RecorderViewModel
    let recording: Recording

    private var isCurrent: Bool {
        viewModel.player.playingRecordingID == recording.id
    }

    private var isPlaying: Bool {
        isCurrent && viewModel.player.isPlaying
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    viewModel.togglePlayback(for: recording)
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(isCurrent ? Color.red : Color.blue)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "暂停" : "播放")

                VStack(alignment: .leading, spacing: 3) {
                    Text(recording.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                Text(AudioTimeFormatter.string(from: isCurrent ? viewModel.player.currentTime : recording.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if isCurrent {
                Slider(value: progressBinding, in: 0...max(viewModel.player.duration, 0.1)) {
                    Text("播放进度")
                }
                .tint(.red)
            }
        }
        .padding(.vertical, 6)
    }

    private var subtitle: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: recording.createdAt)
    }

    private var progressBinding: Binding<Double> {
        Binding(
            get: { viewModel.player.currentTime },
            set: { viewModel.seek(to: $0, for: recording) }
        )
    }
}
