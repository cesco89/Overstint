import Foundation

/// Deterministic bilingual (EN/IT) post-processing utilities shared by AI parsing services.
enum AIParsingHelpers: Sendable {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let validYearRange = 1950...2100

    private static let stopwords: Set<String> = [
        "and", "or", "the", "with", "for", "of", "in", "on", "to", "a", "an",
        "e", "ed", "o", "con", "per", "di", "del", "della", "dello", "dei", "degli", "delle",
        "il", "lo", "la", "i", "gli", "le", "un", "una", "al", "allo", "alla", "kit"
    ]

    private static let ambiguousSingleTokens: Set<String> = [
        "olio", "oil", "freni", "freno", "brake", "brakes", "gomme", "gomma",
        "tire", "tires", "tyre", "tyres", "pneumatico", "pneumatici",
        "service", "fluid", "liquido", "filter", "filtro", "front", "rear",
        "anteriore", "anteriori", "posteriore", "posteriori", "set", "treno"
    ]

    /// Ordered from most specific phrases to broader keywords so phrase consumption prevents shadowing
    /// (for example, "olio freni" matches `.brakeFluid` before generic "olio" matches `.serviceTagliando`).
    private static let categorySynonymRules: [(keywords: [String], category: ComponentCategory)] = [
        (
            [
                "liquido freni", "olio freni", "olio dei freni", "spurgo freni", "fluid brake",
                "brake fluid", "clutch fluid", "dot 4", "dot4", "dot 5 1", "dot 5", "dot5"
            ],
            .brakeFluid
        ),
        (
            [
                "revisione forcella", "olio forcella", "paraoli forcella", "front fork service",
                "front fork", "fork oil", "fork seals", "forcella", "forcelle", "fork"
            ],
            .suspensionFork
        ),
        (
            [
                "revisione mono", "revisione ammortizzatore", "rear shock service",
                "rear shock", "monoammortizzatore", "ammortizzatore", "shock absorber", "shock", "mono"
            ],
            .suspensionShock
        ),
        (
            [
                "pastiglie freno anteriori", "pastiglie freni anteriori", "pasticche freno anteriori",
                "pastiglie anteriori", "pastiglie ant", "pasticche anteriori", "pasticche ant",
                "front brake pads", "front brake pad", "brake pads front", "front pads", "front pad"
            ],
            .brakePadsFront
        ),
        (
            [
                "pastiglie freno posteriori", "pastiglie freni posteriori", "pasticche freno posteriori",
                "pastiglie posteriori", "pastiglie post", "pasticche posteriori", "pasticche post",
                "rear brake pads", "rear brake pad", "brake pads rear", "rear pads", "rear pad"
            ],
            .brakePadsRear
        ),
        (
            [
                "pastiglie freno", "pastiglie freni", "pasticche freno", "pastiglie", "pasticche",
                "brake pads", "brake pad"
            ],
            .brakePadsFront
        ),
        (
            [
                "gomme estive", "pneumatici estivi", "treno gomme estive", "treno estivo",
                "summer tire set", "summer tires", "summer tire", "summer tyres", "summer tyre"
            ],
            .tireSetSummer
        ),
        (
            [
                "gomme invernali", "pneumatici invernali", "treno gomme invernali", "treno invernale",
                "winter tire set", "winter tires", "winter tire", "winter tyres", "winter tyre"
            ],
            .tireSetWinter
        ),
        (
            [
                "gomma anteriore", "gomme anteriori", "pneumatico anteriore", "pneumatici anteriori",
                "gomma ant", "pneumatico ant", "front tire", "front tires", "front tyre", "front tyres"
            ],
            .tiresFront
        ),
        (
            [
                "gomma posteriore", "gomme posteriori", "pneumatico posteriore", "pneumatici posteriori",
                "gomma post", "pneumatico post", "rear tire", "rear tires", "rear tyre", "rear tyres"
            ],
            .tiresRear
        ),
        (
            [
                "kit trasmissione", "trasmissione finale", "catena corona pignone",
                "chain sprockets", "chain sprocket", "chain drive", "sprockets", "sprocket",
                "catena", "corona", "pignone", "chain"
            ],
            .chainDrive
        ),
        (
            [
                "gioco valvole", "controllo valvole", "regolazione valvole", "valve clearance check",
                "valve clearance", "valvole", "valves", "valve"
            ],
            .valveClearance
        ),
        (
            [
                "dischi frizione", "kit frizione", "frizione", "clutch plates", "clutch"
            ],
            .clutch
        ),
        (
            [
                "batteria", "battery"
            ],
            .battery
        ),
        (
            [
                "candele", "candela", "spark plugs", "spark plug"
            ],
            .sparkPlugs
        ),
        (
            [
                "cinghia distribuzione", "cinghia di distribuzione", "cinghia servizi",
                "cinghia", "distribuzione", "desmo", "timing belt"
            ],
            .timingBelt
        ),
        (
            [
                "tagliando periodico", "tagliando completo", "scheduled service",
                "cambio olio motore", "cambio olio", "olio motore", "filtro olio",
                "engine oil", "oil filter", "oil change", "tagliando", "olio", "oil"
            ],
            .serviceTagliando
        )
    ]

    /// Trims leading/trailing whitespace and returns `nil` for blank strings.
    static func sanitizedOptionalText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Parses ISO-8601 dates, relative Italian/English tokens (`today`/`oggi`, `yesterday`/`ieri`),
    /// and European numeric dates (`dd/MM/yyyy`, `dd-MM-yyyy`, `dd.MM.yyyy`), rejecting years outside `1950...2100`.
    static func parseDate(
        _ raw: String?,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> Date? {
        guard let trimmed = sanitizedOptionalText(raw) else {
            return nil
        }

        let normalizedRelative = normalizeForMatching(trimmed)
        if normalizedRelative == "today" || normalizedRelative == "oggi" {
            return calendar.startOfDay(for: referenceDate)
        }
        if normalizedRelative == "yesterday" || normalizedRelative == "ieri" {
            let todayStart = calendar.startOfDay(for: referenceDate)
            return calendar.date(byAdding: .day, value: -1, to: todayStart)
        }

        let formats = ["yyyy-MM-dd", "dd/MM/yyyy", "dd-MM-yyyy", "dd.MM.yyyy", "yyyy/MM/dd"]
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = posixLocale
            formatter.timeZone = calendar.timeZone
            formatter.calendar = calendar
            formatter.isLenient = false
            formatter.dateFormat = format
            if let parsed = formatter.date(from: trimmed), isValidYear(parsed, calendar: calendar) {
                return parsed
            }
        }

        let fractionalISO = ISO8601DateFormatter()
        fractionalISO.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = fractionalISO.date(from: trimmed), isValidYear(parsed, calendar: calendar) {
            return parsed
        }

        let standardISO = ISO8601DateFormatter()
        standardISO.formatOptions = [.withInternetDateTime]
        if let parsed = standardISO.date(from: trimmed), isValidYear(parsed, calendar: calendar) {
            return parsed
        }

        return nil
    }

    /// Maps canonical tokens or IT/EN synonyms to `ServiceCategory`.
    static func parseServiceCategory(_ raw: String?) -> ServiceCategory? {
        guard let normalized = normalizedToken(raw) else { return nil }

        switch normalized {
        case "ordinary", "tagliando", "manutenzione", "manutenzione ordinaria", "ordinaria", "routine", "scheduled", "service":
            return .ordinary
        case "unexpectedrepair", "unexpected repair", "unexpected", "repair", "riparazione", "riparazione imprevista", "guasto", "imprevisto", "manutenzione straordinaria", "breakdown":
            return .unexpectedRepair
        case "warranty", "garanzia", "richiamo", "recall", "in garanzia", "warranty claim":
            return .warranty
        default:
            break
        }

        let padded = " \(normalized) "
        if containsAnyPhrase(["garanzia", "warranty", "richiamo", "recall"], in: padded) {
            return .warranty
        }
        if containsAnyPhrase(["riparazione", "guasto", "repair", "unexpected", "imprevisto", "straordinaria", "breakdown"], in: padded) {
            return .unexpectedRepair
        }
        if containsAnyPhrase(["tagliando", "ordinaria", "ordinary", "manutenzione", "service"], in: padded) {
            return .ordinary
        }
        return nil
    }

    /// Maps canonical tokens or IT/EN synonyms to `PerformerType`.
    static func parsePerformerType(_ raw: String?) -> PerformerType? {
        guard let normalized = normalizedToken(raw) else { return nil }

        switch normalized {
        case "authorizeddealer", "authorized dealer", "dealer", "concessionaria", "concessionario", "casa madre", "officina autorizzata", "centro autorizzato":
            return .authorizedDealer
        case "diy", "fai da te", "faidate", "in proprio", "personale", "self":
            return .diy
        case "workshop", "officina", "meccanico", "mechanic", "garage", "gommista", "autofficina", "motofficina":
            return .workshop
        default:
            break
        }

        let padded = " \(normalized) "
        if containsAnyPhrase(["authorized", "dealer", "concessionaria", "concessionario", "casa madre", "autorizzata", "autorizzato", "ufficiale"], in: padded) {
            return .authorizedDealer
        }
        if containsAnyPhrase(["diy", "fai da te", "faidate", "in proprio"], in: padded) {
            return .diy
        }
        if containsAnyPhrase(["workshop", "officina", "meccanico", "mechanic", "garage", "gommista", "autofficina", "motofficina"], in: padded) {
            return .workshop
        }
        return nil
    }

    /// Maps canonical tokens or IT/EN synonyms to `WarrantyClaimType`.
    static func parseWarrantyClaimType(_ raw: String?) -> WarrantyClaimType? {
        guard let normalized = normalizedToken(raw) else { return nil }

        switch normalized {
        case "officialrecall", "official recall", "recall", "richiamo", "richiamo ufficiale", "campagna di richiamo":
            return .officialRecall
        case "extended", "estesa", "estensione", "garanzia estesa", "extended warranty":
            return .extended
        case "legalmanufacturer", "legal manufacturer", "manufacturer", "legal", "legale", "costruttore", "casa madre", "garanzia legale", "factory":
            return .legalManufacturer
        default:
            break
        }

        let padded = " \(normalized) "
        if containsAnyPhrase(["official recall", "recall", "richiamo"], in: padded) {
            return .officialRecall
        }
        if containsAnyPhrase(["extended", "estesa", "estensione"], in: padded) {
            return .extended
        }
        if containsAnyPhrase(["legal", "manufacturer", "legale", "costruttore", "casa madre", "factory"], in: padded) {
            return .legalManufacturer
        }
        return nil
    }

    /// Strips negative or non-finite numbers and rounds valid costs to 2 decimal places.
    static func sanitizedCost(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        let rounded = (value * 100).rounded() / 100
        return rounded == 0 ? 0 : rounded
    }

    /// Resolves sanitized parts, labor, and optional total-override fields for `ServiceLogAIPrefill`.
    static func resolveCostFields(
        partsCost: Double?,
        laborCost: Double?,
        totalCost: Double?
    ) -> (parts: Double?, labor: Double?, totalOverride: Double?) {
        let parts = sanitizedCost(partsCost)
        let labor = sanitizedCost(laborCost)
        let total = sanitizedCost(totalCost)

        guard let total else {
            return (parts, labor, nil)
        }

        if let parts, let labor, abs((parts + labor) - total) <= 0.02 {
            return (parts, labor, nil)
        }

        let computedSum = (parts ?? 0) + (labor ?? 0)
        if abs(computedSum - total) > 0.02 {
            return (parts, labor, total)
        }

        return (parts, labor, nil)
    }

    /// Matches AI-returned component names (with optional fallback OCR/note scan) to vehicle component UUIDs
    /// in deterministic order, deduplicating matches and preferring active, non-paused components.
    static func matchComponentIDs(
        from rawNames: [String],
        searchFallbackText: String? = nil,
        in components: [AIComponentContext]
    ) -> [UUID] {
        guard !components.isEmpty else { return [] }

        let prioritized = prioritizeComponents(components)
        var orderedIDs: [UUID] = []
        var seenIDs = Set<UUID>()

        func appendMatch(_ id: UUID) {
            if seenIDs.insert(id).inserted {
                orderedIDs.append(id)
            }
        }

        for rawName in rawNames {
            let normalizedQuery = normalizeForMatching(rawName)
            guard !normalizedQuery.isEmpty else { continue }

            // 1. Exact normalized name match
            if let exact = prioritized.first(where: { $0.normalizedName == normalizedQuery }) {
                appendMatch(exact.component.id)
                continue
            }

            // 2. Substring or token-overlap match on component names
            if let nameMatch = bestNameOverlapMatch(for: normalizedQuery, in: prioritized) {
                appendMatch(nameMatch.component.id)
                continue
            }

            // 3. Bilingual IT/EN synonym table -> ComponentCategory match
            let matchedCategories = categoriesFromSynonyms(in: normalizedQuery)
            for category in matchedCategories {
                if let categoryMatch = prioritized.first(where: { $0.component.category == category }) {
                    appendMatch(categoryMatch.component.id)
                }
            }
        }

        // Fallback scan of raw OCR/quick-entry text only when explicit names yielded zero matches
        if orderedIDs.isEmpty, let fallback = sanitizedOptionalText(searchFallbackText) {
            let normalizedFallback = normalizeForMatching(fallback)
            if !normalizedFallback.isEmpty {
                let paddedFallback = " \(normalizedFallback) "

                for candidate in prioritized where candidate.normalizedName.count >= 3 {
                    if paddedFallback.contains(" \(candidate.normalizedName) ") {
                        appendMatch(candidate.component.id)
                    }
                }

                let matchedCategories = categoriesFromSynonyms(in: normalizedFallback)
                for category in matchedCategories {
                    if let categoryMatch = prioritized.first(where: { $0.component.category == category }) {
                        appendMatch(categoryMatch.component.id)
                    }
                }
            }
        }

        return orderedIDs
    }

    // MARK: - Private Helpers

    private struct PrioritizedComponent {
        let component: AIComponentContext
        let normalizedName: String
        let meaningfulTokens: Set<String>
    }

    private static func prioritizeComponents(_ components: [AIComponentContext]) -> [PrioritizedComponent] {
        components.enumerated()
            .sorted { lhs, rhs in
                let lhsActiveRank = lhs.element.isActive ? 0 : 1
                let rhsActiveRank = rhs.element.isActive ? 0 : 1
                if lhsActiveRank != rhsActiveRank {
                    return lhsActiveRank < rhsActiveRank
                }
                let lhsPausedRank = lhs.element.isPaused ? 1 : 0
                let rhsPausedRank = rhs.element.isPaused ? 1 : 0
                if lhsPausedRank != rhsPausedRank {
                    return lhsPausedRank < rhsPausedRank
                }
                return lhs.offset < rhs.offset
            }
            .map { _, component in
                let normalized = normalizeForMatching(component.name)
                return PrioritizedComponent(
                    component: component,
                    normalizedName: normalized,
                    meaningfulTokens: meaningfulTokens(from: normalized)
                )
            }
    }

    private static func bestNameOverlapMatch(
        for normalizedQuery: String,
        in prioritized: [PrioritizedComponent]
    ) -> PrioritizedComponent? {
        let paddedQuery = " \(normalizedQuery) "
        let queryTokens = meaningfulTokens(from: normalizedQuery)

        var bestCandidate: PrioritizedComponent?
        var bestScore = 0

        for candidate in prioritized {
            let paddedName = " \(candidate.normalizedName) "
            var score = 0

            if normalizedQuery.count >= 3 && paddedName.contains(paddedQuery) {
                score = max(score, 100 + queryTokens.count)
            }
            if candidate.normalizedName.count >= 3 && paddedQuery.contains(paddedName) {
                score = max(score, 90 + candidate.meaningfulTokens.count)
            }

            let overlap = queryTokens.intersection(candidate.meaningfulTokens)
            if overlap.count >= 2 {
                score = max(score, overlap.count * 10)
            } else if overlap.count == 1,
                      queryTokens.count == 1,
                      let token = overlap.first,
                      token.count >= 4,
                      !ambiguousSingleTokens.contains(token) {
                score = max(score, 10)
            }

            if score > bestScore {
                bestScore = score
                bestCandidate = candidate
            }
        }

        return bestCandidate
    }

    private static func categoriesFromSynonyms(in normalizedText: String) -> [ComponentCategory] {
        var workingText = " \(normalizedText) "
        var matchedCategories: [ComponentCategory] = []
        var seenCategories = Set<ComponentCategory>()

        for rule in categorySynonymRules {
            for keyword in rule.keywords {
                let target = " \(keyword) "
                if workingText.contains(target) {
                    if seenCategories.insert(rule.category).inserted {
                        matchedCategories.append(rule.category)
                    }
                    // Consume matched phrase so later broader rules (e.g. "olio") do not shadow-match.
                    workingText = workingText.replacingOccurrences(of: target, with: " ")
                }
            }
        }

        return matchedCategories
    }

    private static func isValidYear(_ date: Date, calendar: Calendar) -> Bool {
        let year = calendar.component(.year, from: date)
        return validYearRange.contains(year)
    }

    private static func normalizedToken(_ raw: String?) -> String? {
        guard let raw = sanitizedOptionalText(raw) else { return nil }
        let normalized = normalizeForMatching(raw)
        return normalized.isEmpty ? nil : normalized
    }

    private static func normalizeForMatching(_ raw: String) -> String {
        let folded = raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: posixLocale)
            .lowercased()
        let scalars = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(scalars)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func meaningfulTokens(from normalizedText: String) -> Set<String> {
        let tokens = normalizedText
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { $0.count >= 2 && !stopwords.contains($0) }
        return Set(tokens)
    }

    private static func containsAnyPhrase(_ phrases: [String], in paddedText: String) -> Bool {
        phrases.contains { paddedText.contains(" \($0) ") }
    }
}
