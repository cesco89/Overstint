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

        let date = firstRegistrationDate(in: lines, referenceDate: referenceDate, calendar: calendar)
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

    static func merge(
        deterministic: RegistrationTextFields,
        ai: ParsedRegistrationDocument?,
        ocrText: String,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ParsedRegistrationDocument? {
        var date = deterministic.registrationDate
        if date == nil,
           let aiDate = ai?.registrationDate,
           calendar.startOfDay(for: aiDate) <= calendar.startOfDay(for: referenceDate),
           appearsLiterally(aiDate, in: ocrText, calendar: calendar) {
            date = aiDate
        }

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

    /// First valid date attached to a (B) marker. Dates without that marker are never considered,
    /// because the certificate also prints the owner's date of birth.
    private static func firstRegistrationDate(
        in lines: [String],
        referenceDate: Date,
        calendar: Calendar
    ) -> Date? {
        for (index, line) in lines.enumerated() {
            guard let marker = firstMatch(of: firstRegistrationMarker, in: line) else { continue }

            let rest = String(line[marker.upperBound...])
            var candidates = [rest]
            if firstMatch(of: datePattern, in: rest) == nil {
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

            let sameLine = line[marker.upperBound...]
                .drop(while: { $0.isWhitespace || $0 == ":" || $0 == "-" })
            if let value = nonEmpty(String(sameLine)) {
                return value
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

    private static func appearsLiterally(_ date: Date, in text: String, calendar: Calendar) -> Bool {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = components.year, let month = components.month, let day = components.day else {
            return false
        }
        let separators: [String] = [".", "/", "-"]
        let spellings = separators.flatMap { (separator: String) -> [String] in
            return [
                String(format: "%02d\(separator)%02d\(separator)%04d", day, month, year),
                "\(day)\(separator)\(month)\(separator)\(year)"
            ]
        }
        return spellings.contains { text.contains($0) }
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
