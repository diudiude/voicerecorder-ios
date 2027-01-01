import AVFoundation
import Foundation

enum RecordingState: Equatable {
    case idle
    case recording
    case paused
}

/// 基于 AVAudioRecorder 的录音引擎：支持开始/暂停/继续/停止与实时电平采样。
final class AudioRecorderEngine: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published private(set) var state: RecordingState = .idle
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var levels: [Float] = Array(repeating: 0.02, count: 28)
    @Published var errorMessage: String?

    static let levelBarCount = 28

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var currentURL: URL?
    private var recordingStartDate: Date?
    private var accumulatedDuration: TimeInterval = 0
    private var interruptionObserver: NSObjectProtocol?
    private var interruptedDuringRecording = false

    /// 录音正常结束（停止且时长有效）时回调，交由 ViewModel 写入列表。
    var onFinish: ((URL, TimeInterval) -> Void)?

    override init() {
        super.init()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: nil
        ) { [weak self] note in
            self?.handleInterruption(note)
        }
    }

    deinit {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        timer?.invalidate()
        recorder?.stop()
    }

    func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    func start() async -> Bool {
        guard await requestPermission() else {
            publishOnMain {
                self.errorMessage = "未获得麦克风权限，请在「设置 > 隐私 > 麦克风」中开启。"
            }
            return false
        }

        do {
            try FileManager.default.createDirectory(
                at: AppPaths.recordingsDirectory,
                withIntermediateDirectories: true
            )

            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)

            let url = AppPaths.recordingsDirectory.appendingPathComponent(Self.makeFileName())
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100.0,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]

            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = true

            guard recorder.record() else {
                try? session.setActive(false)
                publishOnMain { self.errorMessage = "无法启动录音。" }
                return false
            }

            publishOnMain {
                self.recorder = recorder
                self.currentURL = url
                self.recordingStartDate = Date()
                self.accumulatedDuration = 0
                self.elapsed = 0
                self.errorMessage = nil
                self.state = .recording
                self.startTimer()
            }
            return true
        } catch {
            publishOnMain { self.errorMessage = "录音初始化失败：\(error.localizedDescription)" }
            return false
        }
    }

    func pause() {
        guard state == .recording, let recorder else { return }
        recorder.pause()
        if let start = recordingStartDate {
            accumulatedDuration += Date().timeIntervalSince(start)
        }
        recordingStartDate = nil
        state = .paused
        stopTimer()
        levels = Array(repeating: 0.02, count: Self.levelBarCount)
    }

    func resume() {
        guard state == .paused, let recorder else { return }
        guard recorder.record() else {
            errorMessage = "无法继续录音。"
            return
        }
        recordingStartDate = Date()
        state = .recording
        startTimer()
    }

    /// 结束录音并保留文件；过短（< 0.3 秒）的误触会被丢弃。
    func stop() {
        finish(discard: false)
    }

    /// 放弃本次录音并删除文件。
    func cancel() {
        finish(discard: true)
    }

    private func finish(discard: Bool) {
        guard let recorder, state != .idle else { return }

        if state == .recording, let start = recordingStartDate {
            accumulatedDuration += Date().timeIntervalSince(start)
        }
        stopTimer()
        recorder.stop()

        let url = currentURL
        let duration = accumulatedDuration
        let shouldKeep = !discard && duration >= 0.3

        self.recorder = nil
        self.currentURL = nil
        self.recordingStartDate = nil
        self.accumulatedDuration = 0
        self.interruptedDuringRecording = false
        self.state = .idle
        self.elapsed = 0
        self.levels = Array(repeating: 0.02, count: Self.levelBarCount)
        try? AVAudioSession.sharedInstance().setActive(false)

        if let url {
            if shouldKeep {
                onFinish?(url, duration)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard let recorder, state == .recording else { return }
        if let start = recordingStartDate {
            elapsed = accumulatedDuration + Date().timeIntervalSince(start)
        }
        recorder.updateMeters()
        let power = recorder.averagePower(forChannel: 0)
        let normalized = max(0.02, min(1, (power + 60) / 60))
        levels.append(normalized)
        if levels.count > Self.levelBarCount {
            levels.removeFirst(levels.count - Self.levelBarCount)
        }
    }

    private static func makeFileName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return "recording_\(formatter.string(from: Date())).m4a"
    }

    private func publishOnMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }

    // MARK: - 系统音频中断（来电、其他 App 抢占音频）

    private func handleInterruption(_ note: Notification) {
        guard let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        publishOnMain {
            switch type {
            case .began:
                DiagnosticLog.write("audio interruption began state=\(self.state)")
                if self.state == .recording {
                    self.interruptedDuringRecording = true
                    self.pause()
                    DiagnosticLog.write("auto paused on interruption")
                }
            case .ended:
                let optionsValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                let shouldResume = options.contains(.shouldResume)
                DiagnosticLog.write("audio interruption ended shouldResume=\(shouldResume)")
                if self.interruptedDuringRecording {
                    self.interruptedDuringRecording = false
                    if shouldResume {
                        self.resume()
                        DiagnosticLog.write("auto resumed after interruption")
                    } else {
                        self.errorMessage = "来电或系统音频已结束，录音已暂停，点「继续」可接着录。"
                    }
                }
            @unknown default:
                break
            }
        }
    }

    // MARK: - AVAudioRecorderDelegate

    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        publishOnMain {
            // 只处理非主动 stop() 触发的意外结束（如音频中断、系统回收）。
            guard self.recorder === recorder else { return }
            let url = self.currentURL
            let duration = self.accumulatedDuration
            self.stopTimer()
            self.recorder = nil
            self.state = .idle
            self.elapsed = 0
            self.currentURL = nil
            self.recordingStartDate = nil
            self.accumulatedDuration = 0
            self.interruptedDuringRecording = false
            self.levels = Array(repeating: 0.02, count: Self.levelBarCount)
            try? AVAudioSession.sharedInstance().setActive(false)
            if !flag {
                DiagnosticLog.write("recorder finished unexpectedly; keep=\(duration >= 0.3)")
                self.errorMessage = "录音被系统中断，已保存已录部分。"
                if let url, duration >= 0.3 {
                    self.onFinish?(url, duration)
                }
            }
        }
    }
}
