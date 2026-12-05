import Foundation

struct TransactionExportRow {
    let cardName: String
    let network: String
    let last4: String
    let isArchived: Bool
    let date: Date
    let description: String
    let amount: Double
    let isInitialLoad: Bool
}

enum TransactionExportFormat: String, CaseIterable, Identifiable, Hashable {
    case csv
    case xlsx

    var id: String { rawValue }

    var filenameExtension: String {
        switch self {
        case .csv: "csv"
        case .xlsx: "xlsx"
        }
    }

    var mimeType: String {
        switch self {
        case .csv: "text/csv"
        case .xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        }
    }
}

enum TransactionExporter {
    private static let headers = [
        "Card nickname", "Network", "Last 4", "Card status",
        "Date", "Description", "Amount (USD)", "Initial load"
    ]

    static func data(rows transactions: [TransactionExportRow], format: TransactionExportFormat) -> Data {
        switch format {
        case .csv: csvData(for: transactions)
        case .xlsx: xlsxData(for: transactions)
        }
    }

    static func csvData(for transactions: [TransactionExportRow]) -> Data {
        var rows = [headers.map { csvField($0) }.joined(separator: ",")]
        rows.reserveCapacity(transactions.count + 1)
        for transaction in transactions {
            let fields = [
                csvField(transaction.cardName),
                csvField(transaction.network),
                csvField(transaction.last4),
                csvField(transaction.isArchived ? "Archived" : "Active"),
                csvField(iso8601(transaction.date)),
                csvField(transaction.description),
                csvField(decimal(transaction.amount), protectFormula: false),
                csvField(transaction.isInitialLoad ? "Yes" : "No")
            ]
            rows.append(fields.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
    }

    /// Builds an Office Open XML workbook as a ZIP archive using stored (uncompressed) entries.
    static func xlsxData(for transactions: [TransactionExportRow]) -> Data {
        let allRows = [headers] + transactions.map { transaction in
            [
                transaction.cardName,
                transaction.network,
                transaction.last4,
                transaction.isArchived ? "Archived" : "Active",
                iso8601(transaction.date),
                transaction.description,
                decimal(transaction.amount),
                transaction.isInitialLoad ? "Yes" : "No"
            ]
        }

        var sheetRows = ""
        for (rowIndex, row) in allRows.enumerated() {
            let rowNumber = rowIndex + 1
            sheetRows += "<row r=\"\(rowNumber)\">"
            for (columnIndex, value) in row.enumerated() {
                let reference = "\(columnName(columnIndex + 1))\(rowNumber)"
                if rowIndex > 0, columnIndex == 6 {
                    sheetRows += "<c r=\"\(reference)\"><v>\(xmlEscape(value))</v></c>"
                } else {
                    sheetRows += "<c r=\"\(reference)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xmlEscape(value))</t></is></c>"
                }
            }
            sheetRows += "</row>"
        }

        let worksheet = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>\(sheetRows)</sheetData></worksheet>
        """
        let workbook = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Transactions" sheetId="1" r:id="rId1"/></sheets></workbook>
        """
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>
        """
        let packageRelationships = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>
        """
        let workbookRelationships = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>
        """

        let entries: [(String, Data)] = [
            ("[Content_Types].xml", Data(contentTypes.utf8)),
            ("_rels/.rels", Data(packageRelationships.utf8)),
            ("xl/workbook.xml", Data(workbook.utf8)),
            ("xl/_rels/workbook.xml.rels", Data(workbookRelationships.utf8)),
            ("xl/worksheets/sheet1.xml", Data(worksheet.utf8))
        ]
        return StoredZipArchive.make(entries: entries)
    }

    private static func csvField(_ value: String, protectFormula: Bool = true) -> String {
        var safeValue = value
        if protectFormula {
            let ignorablePrefix = CharacterSet.whitespacesAndNewlines
                .union(CharacterSet(charactersIn: "\u{200B}\u{200C}\u{200D}\u{2060}\u{FEFF}"))
            let firstMeaningful = value.trimmingCharacters(in: ignorablePrefix).first
            if let firstMeaningful, "=+-@".contains(firstMeaningful) {
                safeValue.insert("'", at: safeValue.startIndex)
            }
        }
        return "\"" + safeValue.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func decimal(_ amount: Double) -> String {
        guard amount.isFinite else { return "0.00" }
        return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), amount)
    }

    private static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func columnName(_ number: Int) -> String {
        var value = number
        var name = ""
        while value > 0 {
            let remainder = (value - 1) % 26
            name.unicodeScalars.append(UnicodeScalar(65 + remainder)!)
            value = (value - 1) / 26
        }
        return String(name.reversed())
    }

    private static func xmlEscape(_ value: String) -> String {
        let validScalars = value.unicodeScalars.filter { scalar in
            let code = scalar.value
            return code == 0x9 || code == 0xA || code == 0xD
                || (code >= 0x20 && code <= 0xD7FF)
                || (code >= 0xE000 && code <= 0xFFFD)
                || (code >= 0x10000 && code <= 0x10FFFF)
        }
        return String(String.UnicodeScalarView(validScalars))
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

private enum StoredZipArchive {
    private struct DirectoryEntry {
        let name: Data
        let crc: UInt32
        let size: UInt32
        let localOffset: UInt32
    }

    static func make(entries: [(String, Data)]) -> Data {
        var archive = Data()
        var directory: [DirectoryEntry] = []
        for (path, contents) in entries {
            let name = Data(path.utf8)
            let size = UInt32(contents.count)
            let crc = crc32(contents)
            let localOffset = UInt32(archive.count)

            archive.appendLE(UInt32(0x04034B50))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0x0021))
            archive.appendLE(crc)
            archive.appendLE(size)
            archive.appendLE(size)
            archive.appendLE(UInt16(name.count))
            archive.appendLE(UInt16(0))
            archive.append(name)
            archive.append(contents)
            directory.append(DirectoryEntry(name: name, crc: crc, size: size, localOffset: localOffset))
        }

        let directoryOffset = UInt32(archive.count)
        for entry in directory {
            archive.appendLE(UInt32(0x02014B50))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0x0021))
            archive.appendLE(entry.crc)
            archive.appendLE(entry.size)
            archive.appendLE(entry.size)
            archive.appendLE(UInt16(entry.name.count))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt32(0))
            archive.appendLE(entry.localOffset)
            archive.append(entry.name)
        }
        let directorySize = UInt32(archive.count) - directoryOffset
        archive.appendLE(UInt32(0x06054B50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(directory.count))
        archive.appendLE(UInt16(directory.count))
        archive.appendLE(directorySize)
        archive.appendLE(directoryOffset)
        archive.appendLE(UInt16(0))
        return archive
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = UInt32(bitPattern: -Int32(crc & 1))
                crc = (crc >> 1) ^ (0xEDB8_8320 & mask)
            }
        }
        return ~crc
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0x00FF))
        append(UInt8((value >> 8) & 0x00FF))
    }

    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0x000000FF))
        append(UInt8((value >> 8) & 0x000000FF))
        append(UInt8((value >> 16) & 0x000000FF))
        append(UInt8((value >> 24) & 0x000000FF))
    }
}
