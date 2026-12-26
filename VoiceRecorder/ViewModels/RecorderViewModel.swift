import Foundation
import SwiftUI

/// 串联录音引擎、播放引擎和本地存储的视图模型。
@MainActor
final class RecorderViewModel: ObservableObject {
    @Published private(set) var recordings: [Recording] = []
    @Published var searchText = ""
    @Published var errorMessage: String?

    let recorder = AudioRecorderEngine()
    let player = AudioPlayerEngine()

    private let store = RecordingStore()

    var filteredRecordings: [Recording] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return recordings }
        return recordings.filter { $0.title.localizedCaseInsensitiveContains(keyword) }
    }

    init() {
        recordings = store.recordings
        recorder.onFinish = { [weak self] url, duration in
            Task { @MainActor in
                self?.saveRecording(url: url, duration: duration)
            }
        }
    }

    // MARK: - 录音

    func startRecording() async {
        player.stop()
        errorMessage = nil
        let started = await recorder.start()
        if !started {
            errorMessage = recorder.errorMessage
        }
    }

    func pauseRecording() {
        recorder.pause()
    }

    func resumeRecording() {
        recorder.resume()
        errorMessage = recorder.errorMessage
    }

    func stopRecording() {
        recorder.stop()
        errorMessage = recorder.errorMessage
    }

    func cancelRecording() {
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
    }

    // MARK: - 播放

    func togglePlayback(for recording: Recording) {
        errorMessage = nil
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
