import Foundation

/// Minimal RFC-4180-style parser: quoted fields, escaped quotes (""), LF and CRLF.
///
/// Memory (Phase 4.5): the first version did `Array(text)`, turning the input into [Character].
/// A Character is 16 bytes (it can hold a whole grapheme cluster), so a 12.7 MB file became a
/// ~203 MB array before parsing started. This version walks `text.utf8` -- a view over the
/// string's existing bytes, no copy -- and streams each row to a callback.
/// Byte-level splitting is safe: the delimiters , " \r \n are ASCII, and UTF-8 guarantees an
/// ASCII byte never appears inside a multi-byte character.
public enum CSV {
    private static let quote = UInt8(ascii: "\"")
    private static let comma = UInt8(ascii: ",")
    private static let lf = UInt8(ascii: "\n")
    private static let cr = UInt8(ascii: "\r")

    /// Calls `body` once per row. Return false from `body` to stop early (e.g. after the header).
    public static func forEachRow(_ text: String, _ body: ([String]) throws -> Bool) rethrows {
        var row: [String] = []
        var field: [UInt8] = []
        field.reserveCapacity(64)
        var inQuotes = false
        var pendingQuote = false   // inside quotes, just saw `"`: either an escaped "" or the closing quote

        func endField() {
            row.append(String(decoding: field, as: UTF8.self))
            field.removeAll(keepingCapacity: true)   // reuse the buffer: no allocation per field
        }

        for b in text.utf8 {
            if inQuotes {
                if pendingQuote {
                    pendingQuote = false
                    if b == quote { field.append(quote); continue }   // "" -> literal quote
                    inQuotes = false                                   // it was the closing quote; handle b below
                } else if b == quote {
                    pendingQuote = true
                    continue
                } else {
                    field.append(b)
                    continue
                }
            }
            switch b {
            case quote: inQuotes = true
            case comma: endField()
            case lf:
                endField()
                if try !body(row) { return }
                row.removeAll(keepingCapacity: true)
            case cr: break
            default: field.append(b)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            endField()
            _ = try body(row)
        }
    }

    /// Whole table at once. Kept for tests and small inputs; the extractor streams instead.
    public static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        forEachRow(text) { rows.append($0); return true }
        return rows
    }
}

public protocol Extractor {
    /// Input column names, in source order. Used by the schema contract check.
    func columns() throws -> [String]
    func extract() throws -> [Row]
}

/// Reads CSV text into rows whose values are all `.string`; typing happens in the TypeCast stage.
public struct CSVExtractor: Extractor {
    public let text: String
    public init(text: String) { self.text = text }

    /// Reads only the header row: the parser stops after the first row.
    /// (The first version parsed the whole file here, so every pipeline run parsed it twice.)
    public func columns() throws -> [String] {
        var header: [String] = []
        CSV.forEachRow(text) { header = $0; return false }
        return header
    }

    public func extract() throws -> [Row] {
        var header: [String]?
        var rows: [Row] = []
        CSV.forEachRow(text) { cells in
            guard let names = header else {
                header = cells
                return true
            }
            if cells.count == 1 && cells[0].isEmpty { return true }   // skip blank lines
            var r = Row(minimumCapacity: names.count)
            for (i, name) in names.enumerated() {
                r[name] = .string(i < cells.count ? cells[i] : "")
            }
            rows.append(r)
            return true
        }
        return rows
    }
}
