import XCTest
@testable import VaultCard

final class TransactionExportTests: XCTestCase {
    func testCSVQuotesFieldsAndProtectsFormulaPrefixes() throws {
        let rows = [TransactionExportRow(
            cardName: "Cafe, \"North\"\r\n",
            network: "Visa",
            last4: "4242",
            isArchived: true,
            date: Date(timeIntervalSince1970: 1_700_000_000),
            description: "=SUM(1,1)",
            amount: -12.5,
            isInitialLoad: true
        )]

        let csv = try XCTUnwrap(String(data: TransactionExporter.csvData(for: rows), encoding: .utf8))
        XCTAssertTrue(csv.contains("\"Cafe, \"\"North\"\"\r\n\""))
        XCTAssertTrue(csv.contains("\"'=SUM(1,1)\""))
        XCTAssertTrue(csv.contains("\"-12.50\""))
        XCTAssertTrue(csv.contains("\"Archived\""))
        XCTAssertTrue(csv.contains("\"Yes\""))
        XCTAssertFalse(csv.contains("4242424242424242"))
    }

    func testExcelIsStoredZipWithEscapedInlineStringsAndNumericAmount() throws {
        let rows = [TransactionExportRow(
            cardName: "Travel <card> & more",
            network: "Mastercard",
            last4: "5555",
            isArchived: false,
            date: Date(timeIntervalSince1970: 1_700_000_000),
            description: "=HYPERLINK(\"https://example.test\")",
            amount: 23.45,
            isInitialLoad: false
        )]

        let workbook = TransactionExporter.data(rows: rows, format: .xlsx)
        XCTAssertEqual(Array(workbook.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
        let archiveText = try XCTUnwrap(String(data: workbook, encoding: .isoLatin1))
        XCTAssertTrue(archiveText.contains("[Content_Types].xml"))
        XCTAssertTrue(archiveText.contains("xl/workbook.xml"))
        XCTAssertTrue(archiveText.contains("xl/worksheets/sheet1.xml"))
        XCTAssertTrue(archiveText.contains("&lt;card&gt; &amp; more"))
        XCTAssertTrue(archiveText.contains("=HYPERLINK(&quot;https://example.test&quot;)"))
        XCTAssertTrue(archiveText.contains("<c r=\"G2\"><v>23.45</v></c>"))
        XCTAssertFalse(archiveText.contains("<f>"))
    }
}
