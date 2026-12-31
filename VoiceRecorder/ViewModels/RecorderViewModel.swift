import Foundation
import SwiftUI
import Combine

/// 串联录音引擎、播放引擎和本地存储的视图模型。
@MainActor
final class RecorderViewModel: ObservableObject {
    @Published private(set) var recordings: [Recording] = []
    @Published var searchText = ""
    @Published var errorMessage: String?

    let recorder = AudioRecorderEngine()
    let player = AudioPlayerEngine()

    private let store = RecordingStore()
    private var cancellables = Set<AnyCancellable>()

    var filteredRecordings: [Recording] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return recordings }
        return recordings.filter { $0.title.localizedCaseInsensitiveContains(keyword) }
    }

    init() {
        recordings = store.recordings
        DiagnosticLog.write(DiagnosticLog.header())

        // 关键：SwiftUI 只观察 ViewModel，必须把两个引擎的状态变化转发上去，
        // 否则计时、波形、暂停/完成按钮都不会刷新。
        recorder.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        player.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        recorder.onFinish = { [weak self] url, duration in
            Task { @MainActor in
                self?.saveRecording(url: url, duration: duration)
            }
        }
    }

    // MARK: - 录音

    func startRecording() async {
        DiagnosticLog.write("startRecording requested (state=\(recorder.state))")
        player.stop()
        errorMessage = nil
        let started = await recorder.start()
        DiagnosticLog.write("startRecording result=\(started) state=\(recorder.state)")
        if !started {
            errorMessage = recorder.errorMessage
            if let message = errorMessage { DiagnosticLog.write("start error: \(message)") }
        }
    }

    func pauseRecording() {
        DiagnosticLog.write("pauseRecording (state=\(recorder.state))")
        recorder.pause()
        DiagnosticLog.write("after pause state=\(recorder.state)")
    }

    func resumeRecording() {
        DiagnosticLog.write("resumeRecording (state=\(recorder.state))")
        recorder.resume()
        errorMessage = recorder.errorMessage
        DiagnosticLog.write("after resume state=\(recorder.state)")
    }

    func stopRecording() {
        DiagnosticLog.write("stopRecording (state=\(recorder.state))")
        recorder.stop()
        errorMessage = recorder.errorMessage
        DiagnosticLog.write("after stop state=\(recorder.state)")
    }

    func cancelRecording() {
        DiagnosticLog.write("cancelRecording (state=\(recorder.state))")
        recorder.cancel()
    }

    private func saveRecording(url: URL, duration: TimeInterval) {
        let now = Date()
        let recording = Recording(
            title: Recording.defaultTitle(for: now),
            createdAt: now,
            duration: duration,
            fileName: url.lastPathComponent
        )
        store.add(recording)
        recordings = store.recordings
        let seconds = String(format: "%.2f", duration)
        DiagnosticLog.write("saved recording=\(url.lastPathComponent) duration=\(seconds) total=\(recordings.count)")
    }

    // MARK: - 播放

    func togglePlayback(for recording: Recording) {
        errorMessage = nil
        DiagnosticLog.write("togglePlayback id=\(recording.id) file=\(recording.fileName)")
        player.toggle(url: recording.fileURL, recordingID: recording.id)
        errorMessage = player.errorMessage
    }

    func seek(to time: TimeInterval, for recording: Recording) {
        guard player.playingRecordingID == recording.id else { return }
        player.seek(to: time)
    }

    // MARK: - 管理

    func rename(_ recording: Recording, to title: String) {
        store.rename(recording, to: title)
        recordings = store.recordings
    }

    func delete(_ recording: Recording) {
        if player.playingRecordingID == recording.id {
            player.stop()
        }
        store.delete(recording)
        recordings = store.recordings
    }

    func dismissError() {
        errorMessage = nil
        recorder.errorMessage = nil
        player.errorMessage = nil
    }
}
