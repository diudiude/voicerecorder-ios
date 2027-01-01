import AVFoundation
import CallKit
import Foundation

enum RecordingState: Equatable {
    case idle
    case recording
    case paused
}

/// 基于 AVAudioRecorder 的录音引擎：支持开始/暂停/继续/停止、通话期间持续尝试保持录音与实时电平采样。
final class AudioRecorderEngine: NSObject, ObservableObject, AVAudioRecorderDelegate, CXCallObserverDelegate {
    @Published private(set) var state: RecordingState = .idle
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var levels: [Float] = Array(repeating: 0.02, count: 28)
    @Published var errorMessage: String?

    static let levelBarCount = 28

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var resumeRetryTimer: Timer?
    private var currentURL: URL?
    private var recordingStartDate: Date?
    private var accumulatedDuration: TimeInterval = 0
    private var interruptionObserver: NSObjectProtocol?
    private let callObserver = CXCallObserver()
    private var interruptionActive = false
    private var retryCount = 0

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
        callObserver.setDelegate(self, queue: .main)
    }

    deinit {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        callObserver.setDelegate(nil, queue: nil)
        resumeRetryTimer?.invalidate()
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
            do {
                try session.setCategory(.record, mode: .default)
            } catch {
                // 通话中系统可能拒绝 .record，尝试 .playAndRecord 作为备选
                try session.setCategory(.playAndRecord, mode: .default)
            }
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
                publishOnMain { self.errorMessage = "通话占用了麦克风，请开免提后再点录音。" }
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
            publishOnMain {
                self.errorMessage = "当前无法启动录音（通话占用音频或系统限制）：\(error.localizedDescription)"
            }
            DiagnosticLog.write("start failed: \(error.localizedDescription)")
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
        stopResumeRetry()
        levels = Array(repeating: 0.02, count: Self.levelBarCount)
    }

    func resume() {
        guard state == .paused, let recorder else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
        } catch {
            errorMessage = "当前无法恢复录音（通话占用音频或系统限制），请稍后重试。"
            return
        }
        guard recorder.record() else {
            errorMessage = "无法继续录音，请开免提后重试。"
            return
        }
        recordingStartDate = Date()
        state = .recording
        errorMessage = nil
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

        if state == .recording, let start = recordingStartDate, recorder.isRecording {
            accumulatedDuration += Date().timeIntervalSince(start)
        }
        stopTimer()
        stopResumeRetry()
        recorder.stop()

        let url = currentURL
        let duration = accumulatedDuration
        let shouldKeep = !discard && duration >= 0.3

        self.recorder = nil
        self.currentURL = nil
        self.recordingStartDate = nil
        self.accumulatedDuration = 0
        self.interruptionActive = false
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
        if !recorder.isRecording {
            // 通话期间被系统挂起时不推进计时，持续尝试恢复
            if !interruptionActive {
                attemptResumeRecording()
            }
            return
        }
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

    // MARK: - 通话与音频中断：保持录音，不自动暂停

    private func handleInterruption(_ note: Notification) {
        guard let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        publishOnMain {
            switch type {
            case .began:
                self.interruptionActive = true
                DiagnosticLog.write("audio interruption began, state=\(self.state) (no auto pause)")
                if self.state == .recording {
                    self.startResumeRetry()
                }
            case .ended:
                self.interruptionActive = false
                DiagnosticLog.write("audio interruption ended")
                if self.state == .recording {
                    self.startResumeRetry()
                }
            @unknown default:
                break
            }
        }
    }

    func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        DiagnosticLog.write("call changed uuid=\(call.uuid) connected=\(call.hasConnected) ended=\(call.hasEnded)")
        if state == .recording {
            startResumeRetry()
        }
    }

    private func startResumeRetry() {
        guard state == .recording else { return }
        attemptResumeRecording()
        guard resumeRetryTimer == nil else { return }
        retryCount = 0
        resumeRetryTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.attemptResumeRecording()
        }
    }

    private func stopResumeRetry() {
        resumeRetryTimer?.invalidate()
        resumeRetryTimer = nil
        retryCount = 0
    }

    private func attemptResumeRecording() {
        guard state == .recording, let recorder else {
            stopResumeRetry()
            return
        }
        if recorder.isRecording {
            stopResumeRetry()
            startTimer()
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
            guard recorder.record() else {
                throw NSError(domain: "VoiceRecorder", code: -1, userInfo: [NSLocalizedDescriptionKey: "recorder.record() returned false"])
            }
            stopResumeRetry()
            startTimer()
            DiagnosticLog.write("recording resumed (retry=\(retryCount))")
        } catch {
            retryCount += 1
            DiagnosticLog.write("resume retry \(retryCount) failed: \(error.localizedDescription)")
            if retryCount >= 15 {
                stopResumeRetry()
                errorMessage = "通话期间系统占用了麦克风，未能保持录音；建议开免提或改用手持录音。"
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
            self.stopResumeRetry()
            self.recorder = nil
            self.state = .idle
            self.elapsed = 0
            self.currentURL = nil
            self.recordingStartDate = nil
            self.accumulatedDuration = 0
            self.interruptionActive = false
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
