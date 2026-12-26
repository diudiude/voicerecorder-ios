import XCTest
@testable import VoiceRecorder

final class RecordingTests: XCTestCase {
    func testTimeFormatting() {
        XCTAssertEqual(AudioTimeFormatter.string(from: 0), "00:00")
        XCTAssertEqual(AudioTimeFormatter.string(from: 9), "00:09")
        XCTAssertEqual(AudioTimeFormatter.string(from: 65), "01:05")
        XCTAssertEqual(AudioTimeFormatter.string(from: 3661), "01:01:01")
        XCTAssertEqual(AudioTimeFormatter.string(from: -5), "00:00")
        XCTAssertEqual(AudioTimeFormatter.string(from: .infinity), "00:00")
    }

    func testDefaultTitleContainsTime() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let title = Recording.defaultTitle(for: date)
        XCTAssertFalse(title.isEmpty)
        XCTAssertTrue(title.contains(":"))
    }

    func testRecordingCodableRoundTrip() throws {
        let original = Recording(
            title: "会议记录",
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            duration: 12.5,
            fileName: "recording_20231114_100000.m4a"
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Recording.self, from: data)
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.fileURL.lastPathComponent, original.fileName)
    }
}
