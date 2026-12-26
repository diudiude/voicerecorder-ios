import Foundation

/// 录音列表的本地持久化：元数据写 JSON，音频文件写在 Documents/Recordings。
@MainActor
final class RecordingStore: ObservableObject {
    @Published private(set) var recordings: [Recording] = []

    init() {
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: AppPaths.metadataFile) else {
            recordings = recoverFromFilesystem()
            return
        }
        do {
            let decoded = try JSONDecoder().decode([Recording].self, from: data)
            recordings = decoded
                .filter { FileManager.default.fileExists(atPath: $0.fileURL.path) }
                .sorted { $0.createdAt > $1.createdAt }
        } catch {
            recordings = recoverFromFilesystem()
        }
    }

    func add(_ recording: Recording) {
        recordings.insert(recording, at: 0)
        save()
    }

    func rename(_ recording: Recording, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = recordings.firstIndex(where: { $0.id == recording.id }) else { return }
        recordings[index].title = trimmed
        save()
    }

    func delete(_ recording: Recording) {
        try? FileManager.default.removeItem(at: recording.fileURL)
        recordings.removeAll { $0.id == recording.id }
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: AppPaths.recordingsDirectory,
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(recordings)
            try data.write(to: AppPaths.metadataFile, options: .atomic)
        } catch {
            print("保存录音索引失败: \(error)")
        }
    }

    /// 当索引丢失或损坏时，扫描目录重建列表（时长可能显示为 0）。
    private func recoverFromFilesystem() -> [Recording] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: AppPaths.recordingsDirectory,
            includingPropertiesForKeys: [.creationDateAttribute]
        ) else { return [] }

        return files
            .filter { $0.pathExtension.lowercased() == "m4a" }
            .compactMap { url -> Recording? in
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
                let date = (attributes?[.creationDate] as? Date) ?? Date()
                return Recording(
                    title: Recording.defaultTitle(for: date),
                    createdAt: date,
                    duration: 0,
                    fileName: url.lastPathComponent
                )
            }
            .sorted { $0.createdAt > $1.createdAt }
    }
}
