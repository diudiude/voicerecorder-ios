import Foundation

/// 存储路径集中管理，方便单元测试与数据恢复。
enum AppPaths {
    static let documentsDirectory: URL =
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory

    static let recordingsDirectory: URL =
        documentsDirectory.appendingPathComponent("Recordings", isDirectory: true)

    static let metadataFile: URL =
        documentsDirectory.appendingPathComponent("recordings.json")
}

/// 一条录音的元数据；音频文件本身保存在 Documents/Recordings 下。
struct Recording: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    let createdAt: Date
    let duration: TimeInterval
    let fileName: String

    init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = Date(),
        duration: TimeInterval,
        fileName: String
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.duration = duration
        self.fileName = fileName
    }

    var fileURL: URL {
        AppPaths.recordingsDirectory.appendingPathComponent(fileName)
    }

    static func defaultTitle(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
}

/// 将秒数格式化为 mm:ss 或 hh:mm:ss。
enum AudioTimeFormatter {
    static func string(from seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}
