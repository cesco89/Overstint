import Foundation

/// Fields read deterministically from registration certificate OCR text via EU field markers.
struct RegistrationTextFields: Sendable, Equatable {
    var registrationDate: Date?
    var brand: String?
    var model: String?
}

/// Deterministic, marker-based parser for the Italian registration certificate (libretto).
enum RegistrationTextParser: Sendable {
    private static let firstRegistrationMarker = #"\(\s*B\s*\)|^B\s*\)|^\(\s*B(?![A-Za-z0-9.])"#
    /// Common OCR misreads of the (B) marker, used only when no (B) date was found.
    private static let lookalikeRegistrationMarker = #"\(\s*[8b]\s*\)|^[8b]\s*\)"#
    private static let anyFieldMarker = #"\(\s*[A-Z](?:\s*\.\s*\d+)*\s*\)"#
    private static let brandMarker = #"\(\s*D\s*\.?\s*1\s*\)"#
    private static let modelMarker = #"\(\s*D\s*\.?\s*3\s*\)"#
    private static let datePattern = #"(?<!\d)(\d{1,2})[./-](\d{1,2})[./-](\d{4})(?!\d)"#

    static func parse(
        _ ocrText: String,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> RegistrationTextFields {
        let lines = ocrText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        let date = firstRegistrationDate(markerPattern: firstRegistrationMarker, in: lines, referenceDate: referenceDate, calendar: calendar)
            ?? firstRegistrationDate(markerPattern: lookalikeRegistrationMarker, in: lines, referenceDate: referenceDate, calendar: calendar)
        let brand = fieldValue(markerPattern: brandMarker, in: lines)
        let rawModel = fieldValue(markerPattern: modelMarker, in: lines)

        return RegistrationTextFields(
            registrationDate: date,
            brand: brand,
            model: stripBrandPrefix(model: rawModel, brand: brand)
        )
    }

    static func stripBrandPrefix(model: String?, brand: String?) -> String? {
        guard let trimmedModel = nonEmpty(model) else { return nil }
        guard let trimmedBrand = nonEmpty(brand),
              let range = trimmedModel.range(
                  of: trimmedBrand,
                  options: [.caseInsensitive, .diacriticInsensitive, .anchored]
              )
        else {
            return trimmedModel
        }

        let remainder = trimmedModel[range.upperBound...]
        if let next = remainder.first, !isSeparator(next) {
            return trimmedModel
        }
        return nonEmpty(String(remainder.drop(while: isSeparator)))
    }

    /// Combines deterministic and AI fields. Deterministic values win; the registration date is never taken from the AI.
    static func merge(
        deterministic: RegistrationTextFields,
        ai: ParsedRegistrationDocument?,
        ocrText: String,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ParsedRegistrationDocument? {
        // Only the deterministic (B) date is used. The AI date is ignored on purpose: the certificate
        // also prints the owner's date of birth, and the AI cannot be trusted to tell them apart.
        let date = deterministic.registrationDate

        let year = date.map { calendar.component(.year, from: $0) }
        let brand = nonEmpty(deterministic.brand) ?? nonEmpty(ai?.brand)
        let model = stripBrandPrefix(model: nonEmpty(deterministic.model) ?? ai?.model, brand: brand)
        let licensePlate = ai?.licensePlate
        let vin = ai?.vin

        if brand == nil, model == nil, year == nil, licensePlate == nil, vin == nil, date == nil {
            return nil
        }
        return ParsedRegistrationDocument(
            brand: brand,
            model: model,
            year: year,
            licensePlate: licensePlate,
            vin: vin,
            registrationDate: date
        )
    }

    /// First valid date attached to a registration marker. Dates without that marker are never
    /// considered, because the certificate also prints the owner's date of birth. Same-line text
    /// stops at the next field marker; following lines are read only when no other field starts
    /// on the marker line and stop at the next marker.
    private static func firstRegistrationDate(
        markerPattern: String,
        in lines: [String],
        referenceDate: Date,
        calendar: Calendar
    ) -> Date? {
        for (index, line) in lines.enumerated() {
            guard let marker = firstMatch(of: markerPattern, in: line) else { continue }

            let sameLine = sameLineValue(after: marker, in: line)
            var candidates = [sameLine.text]
            if firstMatch(of: datePattern, in: sameLine.text) == nil, !sameLine.hasLaterMarker {
                for following in lines.dropFirst(index + 1).prefix(2) {
                    if firstMatch(of: anyFieldMarker, in: following) != nil { break }
                    candidates.append(following)
                }
            }

            for candidate in candidates {
                if let date = firstValidDate(in: candidate, referenceDate: referenceDate, calendar: calendar) {
                    return date
                }
            }
        }
        return nil
    }

    private static func firstValidDate(in text: String, referenceDate: Date, calendar: Calendar) -> Date? {
        guard let regex = try? NSRegularExpression(pattern: datePattern) else { return nil }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches {
            let numbers = (1...3).compactMap { group in
                Range(match.range(at: group), in: text).flatMap { Int(text[$0]) }
            }
            guard numbers.count == 3 else { continue }
            if let date = validatedDate(
                day: numbers[0],
                month: numbers[1],
                year: numbers[2],
                referenceDate: referenceDate,
                calendar: calendar
            ) {
                return date
            }
        }
        return nil
    }

    /// Rejects years before 1950, impossible calendar days and future dates.
    private static func validatedDate(
        day: Int,
        month: Int,
        year: Int,
        referenceDate: Date,
        calendar: Calendar
    ) -> Date? {
        guard year >= 1950,
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day))
        else {
            return nil
        }
        let resolved = calendar.dateComponents([.year, .month, .day], from: date)
        guard resolved.year == year, resolved.month == month, resolved.day == day,
              calendar.startOfDay(for: date) <= calendar.startOfDay(for: referenceDate)
        else {
            return nil
        }
        return date
    }

    private static func fieldValue(markerPattern: String, in lines: [String]) -> String? {
        for (index, line) in lines.enumerated() {
            guard let marker = firstMatch(of: markerPattern, in: line) else { continue }

            let sameLine = sameLineValue(after: marker, in: line)
            let trimmedSameLine = sameLine.text.drop(while: { $0.isWhitespace || $0 == ":" || $0 == "-" })
            if let value = nonEmpty(String(trimmedSameLine)) {
                return value
            }
            if sameLine.hasLaterMarker {
                return nil
            }
            guard let following = lines.dropFirst(index + 1).first,
                  firstMatch(of: anyFieldMarker, in: following) == nil
            else {
                return nil
            }
            return nonEmpty(following)
        }
        return nil
    }

    /// Text after a marker on the same line, cut at the next field marker (if any).
    /// `hasLaterMarker` is true when another field starts on the same line.
    private static func sameLineValue(after marker: Range<String.Index>, in line: String) -> (text: String, hasLaterMarker: Bool) {
        let rest = String(line[marker.upperBound...])
        guard let next = firstMatch(of: anyFieldMarker, in: rest) else {
            return (rest, false)
        }
        return (String(rest[..<next.lowerBound]), true)
    }

    private static func firstMatch(of pattern: String, in text: String) -> Range<String.Index>? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else {
            return nil
        }
        return Range(match.range, in: text)
    }

    private static func isSeparator(_ character: Character) -> Bool {
        character.isWhitespace || character == "-" || character == "/"
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
