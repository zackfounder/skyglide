import Foundation

/// A table on its way out of the page: to the clipboard, or into a real Excel file. Cells are values, never formulas.
struct Sheet {
    struct Cell { let text: String, number: Double? }
    let title: String, cols: [(name: String, kind: String)], rows: [[Cell]]

    init?(_ o: Any?) {
        guard let d = o as? [String: Any], let c = d["cols"] as? [[String: Any]], let r = d["rows"] as? [[[String: Any]]], !c.isEmpty else { return nil }
        title = d["title"] as? String ?? ""
        cols = c.map { ($0["name"] as? String ?? "", $0["kind"] as? String ?? "text") }
        rows = r.map { $0.map { Cell(text: $0["s"] as? String ?? "", number: $0["v"] as? Double) } }
    }
    var fileName: String {
        let t = title.map { "/:\\?*\"<>|".contains($0) || $0.isNewline ? "-" : $0 }
        return (t.isEmpty ? "Skyglide" : String(String(t).prefix(80))) + ".xlsx"
    }

    // MARK: Clipboard
    /// Text from a web page that starts like a formula would run when pasted into a spreadsheet, so it gets a leading apostrophe.
    static func inert(_ s: String) -> String {
        let one = s.replacingOccurrences(of: "[\\t\\r\\n]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        guard let c = one.first, "=+@-".contains(c), Double(one.replacingOccurrences(of: ",", with: ".")) == nil else { return one }
        return "'" + one
    }
    var tabbed: String { ([cols.map { Self.inert($0.name) }] + rows.map { $0.map { Self.inert($0.text) } }).map { $0.joined(separator: "\t") }.joined(separator: "\n") }
    var html: String {
        func line(_ c: [String], _ t: String) -> String { "<tr>" + c.map { "<\(t)>\(Self.xml(Self.inert($0)))</\(t)>" }.joined() + "</tr>" }
        return "<meta charset=\"utf-8\"><table>" + line(cols.map(\.name), "th") + rows.map { line($0.map(\.text), "td") }.joined() + "</table>"
    }

    // MARK: Excel
    static func xml(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0xFFFE && $0.value != 0xFFFF || $0 == "\n" || $0 == "\t" }))
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
    static func column(_ i: Int) -> String { i < 26 ? String(UnicodeScalar(65 + i)!) : column(i / 26 - 1) + column(i % 26) }
    /// The money sign of a column, when every price in it has the same one.
    private func sign(_ i: Int) -> String {
        let all = Set(rows.compactMap { r in r[i].number == nil ? nil : r[i].text.filter { !$0.isNumber && !$0.isWhitespace && !".,-".contains($0) } })
        return all.count == 1 && all.first!.count <= 4 ? all.first! : ""
    }
    func xlsx() -> Data {
        // Styles: 0 plain, 1 heading, 2 onwards one per column of prices.
        var formats: [String] = [], style: [Int: Int] = [:]
        for (i, c) in cols.enumerated() where c.kind == "price" {
            let cents = rows.contains { ($0[i].number ?? 0).truncatingRemainder(dividingBy: 1) != 0 }, s = sign(i)
            formats.append((cents ? "#,##0.00" : "#,##0") + (s.isEmpty ? "" : "\\ \"\(s)\"")); style[i] = 1 + formats.count
        }
        func cell(_ r: Int, _ c: Int, _ v: Cell, _ s: Int) -> String {
            let at = "\(Self.column(c))\(r)"
            // A number goes in as a number only when the text says nothing more, so "1 stop" stays readable.
            if let n = v.number, cols[c].kind == "price" ? !sign(c).isEmpty || v.text.allSatisfy({ !$0.isLetter }) : Double(v.text.replacingOccurrences(of: ",", with: ".")) != nil { return "<c r=\"\(at)\" s=\"\(s)\"><v>\(n)</v></c>" }
            return v.text.isEmpty ? "" : "<c r=\"\(at)\" s=\"\(s)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(Self.xml(v.text))</t></is></c>"
        }
        let head = "<row r=\"1\">" + cols.enumerated().map { "<c r=\"\(Self.column($0))1\" s=\"1\" t=\"inlineStr\"><is><t>\(Self.xml($1.name))</t></is></c>" }.joined() + "</row>"
        let body = rows.enumerated().map { r, cells in "<row r=\"\(r + 2)\">" + cells.enumerated().map { cell(r + 2, $0, $1, style[$0] ?? 0) }.joined() + "</row>" }.joined()
        let widths = cols.indices.map { i in "<col min=\"\(i + 1)\" max=\"\(i + 1)\" width=\"\(min(48, max(10, (rows.map { $0[i].text.count } + [cols[i].name.count + 3]).max()! + 2)))\" customWidth=\"1\"/>" }.joined()
        let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main", rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", pack = "http://schemas.openxmlformats.org/package/2006", top = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        let last = "\(Self.column(cols.count - 1))\(rows.count + 1)"
        let sheet = "<worksheet xmlns=\"\(main)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols>\(widths)</cols><sheetData>\(head)\(body)</sheetData><autoFilter ref=\"A1:\(last)\"/></worksheet>"
        let styles = "<styleSheet xmlns=\"\(main)\">" + (formats.isEmpty ? "" : "<numFmts count=\"\(formats.count)\">" + formats.enumerated().map { "<numFmt numFmtId=\"\(164 + $0)\" formatCode=\"\(Self.xml($1))\"/>" }.joined() + "</numFmts>")
            + "<fonts count=\"2\"><font><sz val=\"12\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"12\"/><name val=\"Calibri\"/></font></fonts><fills count=\"3\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill><fill><patternFill patternType=\"solid\"><fgColor rgb=\"FFF0EBDF\"/></patternFill></fill></fills><borders count=\"1\"><border/></borders><cellStyleXfs count=\"1\"><xf/></cellStyleXfs>"
            + "<cellXfs count=\"\(2 + formats.count)\"><xf xfId=\"0\"/><xf xfId=\"0\" fontId=\"1\" fillId=\"2\" applyFont=\"1\" applyFill=\"1\"/>" + formats.indices.map { "<xf xfId=\"0\" numFmtId=\"\(164 + $0)\" applyNumberFormat=\"1\"/>" }.joined() + "</cellXfs></styleSheet>"
        return Zip.stored([
            ("[Content_Types].xml", top + "<Types xmlns=\"\(pack)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/></Types>"),
            ("_rels/.rels", top + "<Relationships xmlns=\"\(pack)/relationships\"><Relationship Id=\"rId1\" Type=\"\(rel)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"),
            ("xl/workbook.xml", top + "<workbook xmlns=\"\(main)\" xmlns:r=\"\(rel)\"><sheets><sheet name=\"Skyglide\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>"),
            ("xl/_rels/workbook.xml.rels", top + "<Relationships xmlns=\"\(pack)/relationships\"><Relationship Id=\"rId1\" Type=\"\(rel)/worksheet\" Target=\"worksheets/sheet1.xml\"/><Relationship Id=\"rId2\" Type=\"\(rel)/styles\" Target=\"styles.xml\"/></Relationships>"),
            ("xl/worksheets/sheet1.xml", top + sheet), ("xl/styles.xml", top + styles),
        ])
    }
}

/// The smallest zip that Excel, Numbers and Finder open: files stored as they are.
enum Zip {
    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }
    static func crc(_ d: Data) -> UInt32 { ~d.reduce(UInt32.max) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) } }
    static func stored(_ files: [(String, String)]) -> Data {
        var out = Data(), list = Data()
        func le<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        for (name, text) in files {
            let n = Data(name.utf8), d = Data(text.utf8), at = UInt32(out.count)
            // Version, UTF-8 names, stored, 1 January 2020, checksum, sizes.
            let info = le(UInt16(20)) + le(UInt16(0x0800)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0x5021)) + le(crc(d)) + le(UInt32(d.count)) + le(UInt32(d.count)) + le(UInt16(n.count)) + le(UInt16(0))
            out += le(UInt32(0x0403_4B50)) + info + n + d
            list += le(UInt32(0x0201_4B50)) + le(UInt16(20)) + info + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt32(0)) + le(at) + n
        }
        let start = UInt32(out.count); out += list
        return out + le(UInt32(0x0605_4B50)) + le(UInt16(0)) + le(UInt16(0)) + le(UInt16(files.count)) + le(UInt16(files.count)) + le(UInt32(list.count)) + le(start) + le(UInt16(0))
    }
}
