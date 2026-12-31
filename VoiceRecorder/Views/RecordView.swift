import SwiftUI

/// 录音主界面：计时、实时波形、开始/暂停/继续/停止/放弃。
struct RecordView: View {
    @ObservedObject var viewModel: RecorderViewModel
    @State private var showError = false

    private var state: RecordingState { viewModel.recorder.state }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer(minLength: 20)

                Text(AudioTimeFormatter.string(from: viewModel.recorder.elapsed))
                    .font(.system(size: 56, weight: .light, design: .monospaced))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .accessibilityLabel("录音时长")

                Text(statusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                WaveformView(
                    levels: viewModel.recorder.levels,
                    active: state == .recording
                )
                .padding(.horizontal, 20)

                Spacer()

                HStack(spacing: 32) {
                    if state == .recording || state == .paused {
                        sideButton(
                            title: "放弃",
                            systemImage: "trash",
                            tint: .secondary
                        ) {
                            viewModel.cancelRecording()
                        }
                        .transition(.opacity)
                    }

                    mainButton

                    if state == .recording || state == .paused {
                        sideButton(
                            title: "保存",
                            systemImage: "checkmark",
                            tint: .blue
                        ) {
                            viewModel.stopRecording()
                        }
                        .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: state)

                Spacer(minLength: 40)
            }
            .padding()
            .navigationTitle("录音")
            .alert("提示", isPresented: $showError) {
                Button("知道了", role: .cancel) { viewModel.dismissError() }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .onChange(of: viewModel.errorMessage) { newValue in
                showError = newValue != nil
            }
        }
    }

    private var statusText: String {
        switch state {
        case .idle: return "轻点下方按钮开始录音"
        case .recording: return "正在录音…"
        case .paused: return "已暂停"
        }
    }

    private var mainButton: some View {
        Button {
            switch state {
            case .idle:
                Task { await viewModel.startRecording() }
            case .recording:
                viewModel.pauseRecording()
            case .paused:
                viewModel.resumeRecording()
            }
        } label: {
            Image(systemName: state == .recording ? "pause.fill" : "mic.fill")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 78, height: 78)
                .background(state == .recording ? Color.orange : Color.red)
                .clipShape(Circle())
                .shadow(color: Color.red.opacity(0.28), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state == .recording ? "暂停录音" : (state == .paused ? "继续录音" : "开始录音"))
    }

    private func sideButton(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 20))
                Text(title)
                    .font(.caption)
            }
            .foregroundStyle(tint)
            .frame(width: 60, height: 60)
        }
        .buttonStyle(.plain)
    }
}
