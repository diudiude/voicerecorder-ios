import Foundation
import UIKit

/// 轻量本地诊断日志，便于真机反馈问题时导出。
enum DiagnosticLog {
    static let fileURL: URL =
        AppPaths.documentsDirectory.appendingPathComponent("diagnostics.log")

    private static let maxBytes = 200_000

    static func write(_ message: String) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let line = "[\(formatter.string(from: Date()))] \(message)\n"

        DispatchQueue.global(qos: .utility).async {
            var data = Data(line.utf8)
            if let existing = try? Data(contentsOf: fileURL) {
                var merged = existing
                if merged.count > maxBytes {
                    merged = Data(merged.suffix(maxBytes / 2))
                }
                merged.append(data)
                data = merged
            }
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    static func header() -> String {
        let device = UIDevice.current
        return "app=VoiceRecorder build=3 ios=\(device.systemVersion) model=\(device.model) bundle=luying"
    }
}
