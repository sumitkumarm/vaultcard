import Foundation
import XCTest
@testable import VaultCard

@MainActor
final class RefreshDiagnosticLogTests: XCTestCase {
    func testRecordWritesOnlyAllowedDiagnosticFields() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("events.jsonl")
        let cardID = UUID()
        let sessionID = UUID()

        RefreshDiagnosticLog.record(
            cardID: cardID.uuidString,
            sessionID: sessionID,
            event: RefreshDiagnosticLog.transactionsSaved,
            rowCount: 3,
            status: 200,
            destinationURL: fileURL
        )

        let data = try Data(contentsOf: fileURL)
        let line = try XCTUnwrap(String(data: data, encoding: .utf8)?.split(separator: "\n").first)
        let entry = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        XCTAssertEqual(Set(entry.keys), ["timestamp", "cardID", "sessionID", "event", "rowCount", "status"])
        XCTAssertEqual(entry["cardID"] as? String, cardID.uuidString)
        XCTAssertEqual(entry["sessionID"] as? String, sessionID.uuidString)
        XCTAssertEqual(entry["event"] as? String, RefreshDiagnosticLog.transactionsSaved)
        XCTAssertEqual(entry["rowCount"] as? Int, 3)
        XCTAssertEqual(entry["status"] as? Int, 200)
    }

    func testRecordRejectsNonconstantEventNames() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("events.jsonl")

        RefreshDiagnosticLog.record(
            cardID: UUID().uuidString,
            sessionID: UUID(),
            event: "Merchant Name",
            destinationURL: fileURL
        )

        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }
}
