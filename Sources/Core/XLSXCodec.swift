import Foundation
import Compression

public struct XLSXRow: Sendable {
    public let rowNumber: Int
    public let hidden: Bool
    public let cells: [String]
}

public enum XLSXCellValue: Sendable {
    case string(String)
    case int(Int)
}

public struct XLSXSheetSpec: Sendable {
    public let name: String
    public let colWidths: [Double]
    public let rows: [[(value: XLSXCellValue, style: Int)]]
    public let freezeHeader: Bool
    public let headerRowHeight: Double
    public let autoFilterRange: String?
    public let textFormatRangeRows: Int

    public init(
        name: String,
        colWidths: [Double],
        rows: [[(value: XLSXCellValue, style: Int)]],
        freezeHeader: Bool = true,
        headerRowHeight: Double = 25,
        autoFilterRange: String? = nil,
        textFormatRangeRows: Int = 0
    ) {
        self.name = name
        self.colWidths = colWidths
        self.rows = rows
        self.freezeHeader = freezeHeader
        self.headerRowHeight = headerRowHeight
        self.autoFilterRange = autoFilterRange
        self.textFormatRangeRows = textFormatRangeRows
    }
}

public enum XLSXCodec {

    // MARK: - CRC32

    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    // MARK: - Raw DEFLATE / INFLATE (ZIP Method 8) via Apple Compression

    private static func rawDeflate(_ input: Data) -> Data? {
        if input.isEmpty { return Data() }
        return input.withUnsafeBytes { rawBuf -> Data? in
            guard let srcPtr = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return nil }
            var stream = compression_stream(
                dst_ptr: UnsafeMutablePointer<UInt8>.allocate(capacity: 1),
                dst_size: 0,
                src_ptr: srcPtr,
                src_size: 0,
                state: nil
            )
            let dummy = stream.dst_ptr
            defer { dummy.deallocate() }
            guard compression_stream_init(&stream, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
                return nil
            }
            defer { compression_stream_destroy(&stream) }
            stream.src_ptr = srcPtr
            stream.src_size = input.count
            let chunkSize = 65536
            let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
            defer { dstBuf.deallocate() }
            var output = Data()
            while true {
                stream.dst_ptr = dstBuf
                stream.dst_size = chunkSize
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    output.append(dstBuf, count: produced)
                }
                if status == COMPRESSION_STATUS_END {
                    return output
                }
                if status == COMPRESSION_STATUS_ERROR {
                    return nil
                }
            }
        }
    }

    private static func rawInflate(_ input: Data, maxSize: Int) -> Data? {
        if input.isEmpty { return Data() }
        return input.withUnsafeBytes { rawBuf -> Data? in
            guard let srcPtr = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return nil }
            var stream = compression_stream(
                dst_ptr: UnsafeMutablePointer<UInt8>.allocate(capacity: 1),
                dst_size: 0,
                src_ptr: srcPtr,
                src_size: 0,
                state: nil
            )
            let dummy = stream.dst_ptr
            defer { dummy.deallocate() }
            guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
                return nil
            }
            defer { compression_stream_destroy(&stream) }
            stream.src_ptr = srcPtr
            stream.src_size = input.count
            let chunkSize = 65536
            let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
            defer { dstBuf.deallocate() }
            var output = Data()
            while true {
                stream.dst_ptr = dstBuf
                stream.dst_size = chunkSize
                let status = compression_stream_process(&stream, 0)
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    if output.count + produced > maxSize { return nil }
                    output.append(dstBuf, count: produced)
                }
                if status == COMPRESSION_STATUS_END {
                    return output
                }
                if status == COMPRESSION_STATUS_ERROR {
                    return nil
                }
                if produced == 0 && stream.src_size == 0 {
                    return output
                }
            }
        }
    }

    // MARK: - Little-Endian Helpers

    private static func readU16(_ d: Data, _ o: Int) -> UInt16 {
        UInt16(d[o]) | (UInt16(d[o + 1]) << 8)
    }

    private static func readU32(_ d: Data, _ o: Int) -> UInt32 {
        UInt32(d[o]) | (UInt32(d[o + 1]) << 8) | (UInt32(d[o + 2]) << 16) | (UInt32(d[o + 3]) << 24)
    }

    private static func appendU16(_ d: inout Data, _ v: UInt16) {
        d.append(UInt8(v & 0xFF))
        d.append(UInt8((v >> 8) & 0xFF))
    }

    private static func appendU32(_ d: inout Data, _ v: UInt32) {
        d.append(UInt8(v & 0xFF))
        d.append(UInt8((v >> 8) & 0xFF))
        d.append(UInt8((v >> 16) & 0xFF))
        d.append(UInt8((v >> 24) & 0xFF))
    }

    // MARK: - ZIP Reader & Writer

    private static func unzip(_ archive: Data, maxTotalSize: Int = 48 << 20, maxFileSize: Int = 8 << 20) throws -> [String: Data] {
        guard archive.count >= 22 else {
            throw NevaError("Нужна книга .xlsx без пароля, не более 8 МБ.")
        }
        // Locate End of Central Directory (0x06054b50)
        let searchStart = max(0, archive.count - 65557)
        var eocdOffset = -1
        for i in stride(from: archive.count - 22, through: searchStart, by: -1) {
            if archive[i] == 0x50 && archive[i + 1] == 0x4B && archive[i + 2] == 0x05 && archive[i + 3] == 0x06 {
                eocdOffset = i
                break
            }
        }
        guard eocdOffset >= 0 else {
            throw NevaError("Нужна книга .xlsx без пароля, не более 8 МБ.")
        }
        let cdCount = Int(readU16(archive, eocdOffset + 10))
        let cdOffset = Int(readU32(archive, eocdOffset + 16))
        guard cdOffset >= 0 && cdOffset < archive.count else {
            throw NevaError("Нужна книга .xlsx без пароля, не более 8 МБ.")
        }

        var files: [String: Data] = [:]
        var pos = cdOffset
        var totalOut = 0
        for _ in 0..<cdCount {
            guard pos + 46 <= archive.count, readU32(archive, pos) == 0x02014B50 else { break }
            let flags = readU16(archive, pos + 8)
            if (flags & 0x01) != 0 {
                throw NevaError("Нужна книга .xlsx без пароля, не более 8 МБ.")
            }
            let method = readU16(archive, pos + 10)
            let compSize = Int(readU32(archive, pos + 20))
            let uncompSize = Int(readU32(archive, pos + 24))
            let nameLen = Int(readU16(archive, pos + 28))
            let extraLen = Int(readU16(archive, pos + 30))
            let commentLen = Int(readU16(archive, pos + 32))
            let localOffset = Int(readU32(archive, pos + 42))
            guard pos + 46 + nameLen <= archive.count else { break }
            let nameData = archive.subdata(in: (pos + 46)..<(pos + 46 + nameLen))
            let name = String(data: nameData, encoding: .utf8) ?? ""
            pos += 46 + nameLen + extraLen + commentLen

            if name.hasSuffix("/") || uncompSize > maxFileSize { continue }
            guard localOffset + 30 <= archive.count, readU32(archive, localOffset) == 0x04034B50 else { continue }
            let lNameLen = Int(readU16(archive, localOffset + 26))
            let lExtraLen = Int(readU16(archive, localOffset + 28))
            let dataStart = localOffset + 30 + lNameLen + lExtraLen
            guard dataStart >= 0, dataStart + compSize <= archive.count else { continue }
            let payload = archive.subdata(in: dataStart..<(dataStart + compSize))
            let decoded: Data
            if method == 0 {
                decoded = payload
            } else if method == 8 {
                guard let inf = rawInflate(payload, maxSize: maxFileSize) else {
                    throw NevaError("Нужна книга .xlsx без пароля, не более 8 МБ.")
                }
                decoded = inf
            } else {
                continue
            }
            totalOut += decoded.count
            if totalOut > maxTotalSize {
                throw NevaError("Нужна книга .xlsx без пароля, не более 8 МБ.")
            }
            files[name] = decoded
        }
        return files
    }

    private static func makeZip(_ entries: [(name: String, data: Data)]) -> Data {
        var out = Data()
        var central = Data()
        for entry in entries {
            let nameBytes = Data(entry.name.utf8)
            let raw = entry.data
            let crc = crc32(raw)
            let compressed = rawDeflate(raw)
            let useDeflate = compressed != nil && compressed!.count < raw.count
            let body = useDeflate ? compressed! : raw
            let method: UInt16 = useDeflate ? 8 : 0
            let offset = UInt32(out.count)

            // Local file header
            appendU32(&out, 0x04034B50)
            appendU16(&out, 20)
            appendU16(&out, 0x0800) // UTF-8
            appendU16(&out, method)
            appendU16(&out, 0)
            appendU16(&out, 0)
            appendU32(&out, crc)
            appendU32(&out, UInt32(body.count))
            appendU32(&out, UInt32(raw.count))
            appendU16(&out, UInt16(nameBytes.count))
            appendU16(&out, 0)
            out.append(nameBytes)
            out.append(body)

            // Central directory header
            appendU32(&central, 0x02014B50)
            appendU16(&central, 20)
            appendU16(&central, 20)
            appendU16(&central, 0x0800)
            appendU16(&central, method)
            appendU16(&central, 0)
            appendU16(&central, 0)
            appendU32(&central, crc)
            appendU32(&central, UInt32(body.count))
            appendU32(&central, UInt32(raw.count))
            appendU16(&central, UInt16(nameBytes.count))
            appendU16(&central, 0)
            appendU16(&central, 0)
            appendU16(&central, 0)
            appendU16(&central, 0)
            appendU32(&central, 0)
            appendU32(&central, offset)
            central.append(nameBytes)
        }
        let cdOffset = UInt32(out.count)
        out.append(central)
        appendU32(&out, 0x06054B50)
        appendU16(&out, 0)
        appendU16(&out, 0)
        appendU16(&out, UInt16(entries.count))
        appendU16(&out, UInt16(entries.count))
        appendU32(&out, UInt32(central.count))
        appendU32(&out, cdOffset)
        appendU16(&out, 0)
        return out
    }

    // MARK: - XML Helpers

    private static func xmlEscape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for scalar in s.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default:
                let v = scalar.value
                // Filter invalid XML 1.0 control chars
                if v == 0x9 || v == 0xA || v == 0xD || (v >= 0x20 && v <= 0xD7FF) || (v >= 0xE000 && v <= 0xFFFD) || (v >= 0x10000 && v <= 0x10FFFF) {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }

    public static func columnName(_ index1Based: Int) -> String {
        var n = index1Based
        var result = ""
        while n > 0 {
            let rem = (n - 1) % 26
            result = String(UnicodeScalar(65 + rem)!) + result
            n = (n - 1) / 26
        }
        return result
    }

    private static func columnIndex(_ cellRef: String) -> Int? {
        var col = 0
        var found = false
        for ch in cellRef.utf8 {
            if ch >= 65 && ch <= 90 {
                col = col * 26 + Int(ch - 64)
                found = true
            } else if ch >= 97 && ch <= 122 {
                col = col * 26 + Int(ch - 96)
                found = true
            } else {
                break
            }
        }
        return found ? col - 1 : nil
    }

    // MARK: - Read First Sheet from XLSX

    public static func readFirstSheet(data: Data) throws -> [XLSXRow] {
        guard data.count <= (8 << 20) else {
            throw NevaError("Нужна книга .xlsx без пароля, не более 8 МБ.")
        }
        let files = try unzip(data)
        guard !files.isEmpty else {
            throw NevaError("Нужна книга .xlsx без пароля, не более 8 МБ.")
        }

        // 1. Parse shared strings if present
        var sharedStrings: [String] = []
        if let ssData = files["xl/sharedStrings.xml"] {
            let parser = SharedStringsParser()
            sharedStrings = parser.parse(ssData)
        }

        // 2. Find first sheet path
        var sheetPath = "xl/worksheets/sheet1.xml"
        if let wbData = files["xl/workbook.xml"], let relsData = files["xl/_rels/workbook.xml.rels"] {
            if let rID = WorkbookFirstSheetParser().parse(wbData),
               let target = WorkbookRelsParser().parse(relsData)[rID] {
                var clean = target
                if clean.hasPrefix("/") { clean.removeFirst() }
                if !clean.hasPrefix("xl/") { clean = "xl/" + clean }
                if files[clean] != nil { sheetPath = clean }
            }
        }
        guard let sheetData = files[sheetPath] else {
            throw NevaError("Не найден первый лист Excel.")
        }

        let sheetParser = SheetXMLParser(sharedStrings: sharedStrings)
        return try sheetParser.parse(sheetData)
    }

    public static func readAllSheets(data: Data) throws -> [String: [[String]]] {
        let files = try unzip(data)
        var sharedStrings: [String] = []
        if let ssData = files["xl/sharedStrings.xml"] {
            sharedStrings = SharedStringsParser().parse(ssData)
        }
        var result: [String: [[String]]] = [:]
        if let wbData = files["xl/workbook.xml"], let relsData = files["xl/_rels/workbook.xml.rels"] {
            let sheets = WorkbookAllSheetsParser().parse(wbData)
            let rels = WorkbookRelsParser().parse(relsData)
            for (name, rID) in sheets {
                guard var target = rels[rID] else { continue }
                if target.hasPrefix("/") { target.removeFirst() }
                if !target.hasPrefix("xl/") { target = "xl/" + target }
                if let sheetData = files[target] {
                    let rows = try SheetXMLParser(sharedStrings: sharedStrings).parse(sheetData)
                    result[name] = rows.map(\.cells)
                }
            }
        }
        return result
    }

    // MARK: - Write XLSX Workbook

    public static func writeWorkbook(sheets: [XLSXSheetSpec]) -> Data {
        var entries: [(String, Data)] = []

        // [Content_Types].xml
        var ct = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
        <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
        """
        for i in 1...sheets.count {
            ct += "<Override PartName=\"/xl/worksheets/sheet\(i).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
        }
        ct += "</Types>"
        entries.append(("[Content_Types].xml", Data(ct.utf8)))

        // _rels/.rels
        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """
        entries.append(("_rels/.rels", Data(rootRels.utf8)))

        // xl/workbook.xml & xl/_rels/workbook.xml.rels
        var wb = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <sheets>
        """
        var wbRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        """
        for (idx, s) in sheets.enumerated() {
            let n = idx + 1
            wb += "<sheet name=\"\(xmlEscape(s.name))\" sheetId=\"\(n)\" r:id=\"rId\(n)\"/>"
            wbRels += "<Relationship Id=\"rId\(n)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\(n).xml\"/>"
        }
        wb += "</sheets></workbook>"
        wbRels += "<Relationship Id=\"rId\(sheets.count + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"
        wbRels += "</Relationships>"
        entries.append(("xl/workbook.xml", Data(wb.utf8)))
        entries.append(("xl/_rels/workbook.xml.rels", Data(wbRels.utf8)))

        // xl/styles.xml (style 0 = normal, style 1 = header white bold on #123037, style 2 = text numFmt 49)
        let styles = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <fonts count="2">
          <font><sz val="11"/><name val="Calibri"/></font>
          <font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
        </fonts>
        <fills count="3">
          <fill><patternFill patternType="none"/></fill>
          <fill><patternFill patternType="gray125"/></fill>
          <fill><patternFill patternType="solid"><fgColor rgb="FF123037"/><bgColor indexed="64"/></patternFill></fill>
        </fills>
        <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
        <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
        <cellXfs count="3">
          <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
          <xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment vertical="center"/></xf>
          <xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
        </cellXfs>
        </styleSheet>
        """
        entries.append(("xl/styles.xml", Data(styles.utf8)))

        // Worksheets
        for (idx, s) in sheets.enumerated() {
            var xml = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
            """
            if s.freezeHeader {
                xml += """
                <sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>
                """
            }
            if !s.colWidths.isEmpty {
                xml += "<cols>"
                for (cIdx, w) in s.colWidths.enumerated() {
                    let c = cIdx + 1
                    xml += "<col min=\"\(c)\" max=\"\(c)\" width=\"\(w)\" customWidth=\"1\"/>"
                }
                xml += "</cols>"
            }
            xml += "<sheetData>"
            for (rIdx, row) in s.rows.enumerated() {
                let rNum = rIdx + 1
                let isHeader = (rIdx == 0 && s.headerRowHeight > 0)
                if isHeader {
                    xml += "<row r=\"\(rNum)\" ht=\"\(s.headerRowHeight)\" customHeight=\"1\">"
                } else {
                    xml += "<row r=\"\(rNum)\">"
                }
                for (cIdx, cell) in row.enumerated() {
                    let ref = "\(columnName(cIdx + 1))\(rNum)"
                    let styleAttr = cell.style > 0 ? " s=\"\(cell.style)\"" : ""
                    switch cell.value {
                    case .string(let str):
                        // Literal inline string (never evaluated as a formula even if starting with '=')
                        xml += "<c r=\"\(ref)\" t=\"inlineStr\"\(styleAttr)><is><t xml:space=\"preserve\">\(xmlEscape(str))</t></is></c>"
                    case .int(let num):
                        xml += "<c r=\"\(ref)\"\(styleAttr)><v>\(num)</v></c>"
                    }
                }
                xml += "</row>"
            }
            if s.textFormatRangeRows > 0 {
                let startRow = s.rows.count + 1
                let endRow = max(startRow, s.textFormatRangeRows)
                for rNum in startRow...endRow {
                    xml += "<row r=\"\(rNum)\"><c r=\"A\(rNum)\" s=\"2\"/></row>"
                }
            }
            xml += "</sheetData>"
            if let af = s.autoFilterRange {
                xml += "<autoFilter ref=\"\(af)\"/>"
            }
            xml += "</worksheet>"
            entries.append(("xl/worksheets/sheet\(idx + 1).xml", Data(xml.utf8)))
        }

        return makeZip(entries)
    }

    // MARK: - XML Parsers

    private final class SharedStringsParser: NSObject, XMLParserDelegate {
        private var strings: [String] = []
        private var inSI = false
        private var inT = false
        private var current = ""

        func parse(_ data: Data) -> [String] {
            let p = XMLParser(data: data)
            p.delegate = self
            p.parse()
            return strings
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
            if name == "si" {
                inSI = true
                current = ""
            } else if name == "t" && inSI {
                inT = true
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inT { current += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
            if name == "t" {
                inT = false
            } else if name == "si" {
                strings.append(current)
                inSI = false
            }
        }
    }

    private final class WorkbookFirstSheetParser: NSObject, XMLParserDelegate {
        private var firstRID: String?

        func parse(_ data: Data) -> String? {
            let p = XMLParser(data: data)
            p.delegate = self
            p.parse()
            return firstRID
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
            if name == "sheet" && firstRID == nil {
                firstRID = attributeDict["r:id"] ?? attributeDict["id"]
            }
        }
    }

    private final class WorkbookAllSheetsParser: NSObject, XMLParserDelegate {
        private var sheets: [(String, String)] = []

        func parse(_ data: Data) -> [(String, String)] {
            let p = XMLParser(data: data)
            p.delegate = self
            p.parse()
            return sheets
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
            if name == "sheet", let sName = attributeDict["name"], let rID = attributeDict["r:id"] ?? attributeDict["id"] {
                sheets.append((sName, rID))
            }
        }
    }

    private final class WorkbookRelsParser: NSObject, XMLParserDelegate {
        private var rels: [String: String] = [:]

        func parse(_ data: Data) -> [String: String] {
            let p = XMLParser(data: data)
            p.delegate = self
            p.parse()
            return rels
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
            if name == "Relationship", let id = attributeDict["Id"], let target = attributeDict["Target"] {
                rels[id] = target
            }
        }
    }

    private final class SheetXMLParser: NSObject, XMLParserDelegate {
        private let sharedStrings: [String]
        private var rows: [XLSXRow] = []
        private var currentRowNum = 0
        private var currentRowHidden = false
        private var currentCells: [String] = []
        private var currentColIndex = 0
        private var currentCellType = ""
        private var inV = false
        private var inT = false
        private var inIS = false
        private var cellBuf = ""
        private var parseFailed = false

        init(sharedStrings: [String]) {
            self.sharedStrings = sharedStrings
        }

        func parse(_ data: Data) throws -> [XLSXRow] {
            let p = XMLParser(data: data)
            p.delegate = self
            if !p.parse() || parseFailed {
                throw NevaError("Ошибка чтения строки Excel.")
            }
            return rows
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
            switch name {
            case "row":
                if rows.count > 10000 {
                    parseFailed = true
                    parser.abortParsing()
                    return
                }
                currentRowNum = Int(attributeDict["r"] ?? "") ?? (rows.count + 1)
                currentRowHidden = (attributeDict["hidden"] == "1" || attributeDict["hidden"] == "true")
                currentCells = []
            case "c":
                currentCellType = attributeDict["t"] ?? ""
                if let ref = attributeDict["r"], let idx = columnIndex(ref) {
                    currentColIndex = idx
                } else {
                    currentColIndex = currentCells.count
                }
                cellBuf = ""
            case "v":
                inV = true
                cellBuf = ""
            case "is":
                inIS = true
                cellBuf = ""
            case "t":
                if inIS { inT = true }
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inV || inT {
                cellBuf += string
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
            switch name {
            case "v":
                inV = false
            case "t":
                inT = false
            case "is":
                inIS = false
            case "c":
                var val = cellBuf
                if currentCellType == "s", let idx = Int(val.trimmingCharacters(in: .whitespaces)), idx >= 0, idx < sharedStrings.count {
                    val = sharedStrings[idx]
                }
                if currentColIndex >= 0 && currentColIndex < 256 {
                    while currentCells.count <= currentColIndex {
                        currentCells.append("")
                    }
                    currentCells[currentColIndex] = val
                }
            case "row":
                rows.append(XLSXRow(rowNumber: currentRowNum, hidden: currentRowHidden, cells: currentCells))
            default:
                break
            }
        }
    }
}
