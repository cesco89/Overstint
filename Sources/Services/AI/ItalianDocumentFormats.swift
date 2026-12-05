import Foundation

/// Deterministic reading of Italian amounts and dates in OCR or PDF text. No AI, no device locale.
enum ItalianDocumentFormats: Sendable {
    /// `1.234,56`, `1234,56`, `85,00` (comma decimals) or `85.00` (dot, exactly 2 decimals).
    /// Signs and currency symbols around the number are ignored: callers get magnitudes.
    private static let amountPattern = #"(?<![\d.,])(\d{1,3}(?:\.\d{3})+|\d+),(\d{2})(?![\d,])|(?<![\d.,])(\d+)\.(\d{2})(?![\d.])"#
    /// `dd/mm/yyyy`, `dd.mm.yyyy`, `dd-mm-yyyy` (day and month may have one digit).
    private static let datePattern = #"(?<!\d)(\d{1,2})[./-](\d{1,2})[./-](\d{4})(?!\d)"#

    /// Trimmed, non-empty lines.
    static func lines(of text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Every amount in `text`, left to right, as positive values.
    static func amounts(in text: String) -> [Double] {
        guard let regex = try? NSRegularExpression(pattern: amountPattern) else { return [] }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return matches.compactMap { match -> Double? in
            for (integerGroup, decimalGroup) in [(1, 2), (3, 4)] {
                if let integerRange = Range(match.range(at: integerGroup), in: text),
                   let decimalRange = Range(match.range(at: decimalGroup), in: text) {
                    let integer = String(text[integerRange]).replacingOccurrences(of: ".", with: "")
                    return Double(integer + "." + String(text[decimalRange]))
                }
            }
            return nil
        }
    }

    /// First amount in `raw`, or nil.
    static func parseAmount(_ raw: String) -> Double? {
        amounts(in: raw).first
    }

    /// Every valid date in `text`, left to right (years 1950...2100, real calendar days only).
    static func dates(in text: String, calendar: Calendar) -> [Date] {
        guard let regex = try? NSRegularExpression(pattern: datePattern) else { return [] }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return matches.compactMap { match -> Date? in
            let numbers = (1...3).compactMap { group -> Int? in
                Range(match.range(at: group), in: text).flatMap { Int(text[$0]) }
            }
            guard numbers.count == 3 else { return nil }
            return validDate(day: numbers[0], month: numbers[1], year: numbers[2], calendar: calendar)
        }
    }

    /// First valid date in `text`, or nil.
    static func firstDate(in text: String, calendar: Calendar) -> Date? {
        dates(in: text, calendar: calendar).first
    }

    /// Splits `line` at the first case-insensitive match of `pattern`: trimmed text before and after it.
    /// Nil when the pattern does not match.
    static func split(_ line: String, at pattern: String) -> (before: String, after: String)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range, in: line)
        else {
            return nil
        }
        return (
            String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces),
            String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        )
    }

    /// True when `pattern` matches `text` (case-insensitive).
    static func contains(_ pattern: String, in text: String) -> Bool {
        split(text, at: pattern) != nil
    }

    private static func validDate(day: Int, month: Int, year: Int, calendar: Calendar) -> Date? {
        guard (1950...2100).contains(year),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day))
        else {
            return nil
        }
        let resolved = calendar.dateComponents([.year, .month, .day], from: date)
        guard resolved.year == year, resolved.month == month, resolved.day == day else { return nil }
        return date
    }
}
