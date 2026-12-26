import AVFoundation
import Foundation

/// 基于 AVAudioPlayer 的播放器：支持播放/暂停/继续/拖动进度。
final class AudioPlayerEngine: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var playingRecordingID: UUID?
    @Published var errorMessage: String?

    private var player: AVAudioPlayer?
    private var timer: Timer?

    deinit {
        timer?.invalidate()
        player?.stop()
    }

    func play(url: URL, recordingID: UUID) {
        stopTimer()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)

            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()

            self.player = player
            self.duration = player.duration
            self.currentTime = 0
            self.playingRecordingID = recordingID
            self.errorMessage = nil

            guard player.play() else {
                errorMessage = "无法播放该录音。"
                return
            }
            isPlaying = true
            startTimer()
        } catch {
            errorMessage = "播放失败：\(error.localizedDescription)"
        }
    }

    /// 同一条录音：播放中则暂停，暂停中则继续，否则切换播放。
    func toggle(url: URL, recordingID: UUID) {
        if playingRecordingID == recordingID {
            if isPlaying {
                pause()
            } else {
                resume()
            }
        } else {
            play(url: url, recordingID: recordingID)
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        stopTimer()
    }

    func resume() {
        guard let player, player.play() else { return }
        isPlaying = true
        startTimer()
    }

    func stop() {
        player?.stop()
        player = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        playingRecordingID = nil
        stopTimer()
        try? AVAudioSession.sharedInstance().setActive(false)
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        player.currentTime = max(0, min(time, player.duration))
        currentTime = player.currentTime
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard let player, isPlaying else { return }
        currentTime = player.currentTime
    }

    // MARK: - AVAudioPlayerDelegate

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        publishOnMain {
            guard self.player === player else { return }
            self.isPlaying = false
            self.currentTime = 0
            self.playingRecordingID = nil
            self.stopTimer()
            try? AVAudioSession.sharedInstance().setActive(false)
        }
    }

    private func publishOnMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }
}
