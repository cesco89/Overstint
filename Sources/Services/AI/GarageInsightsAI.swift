import Foundation

/// On-device Apple Intelligence orchestrator producing 2–3 concise bilingual garage insights
/// with a 7-day `UserDefaults` cache and deterministic offline fallback (`REQ-19`).
struct GarageInsightsAI: Sendable {
    private static let cacheDefaultsKey = "analytics.garageInsights.weeklyCache.v1"
    private static let maxCachedEntries = 24

    private let aiService: any LocalAIServiceProviding
    private let defaultsSuiteName: String?
    private let cacheTTL: TimeInterval
    private let aiTimeout: Duration
    private let aiGate: OnDeviceAIGate

    init(
        aiService: any LocalAIServiceProviding = LocalAIService.shared,
        defaultsSuiteName: String? = nil,
        cacheTTL: TimeInterval = 7 * 86_400,
        aiTimeout: Duration = OnDeviceAIRequest.defaultTimeout,
        aiGate: OnDeviceAIGate = .garageInsights
    ) {
        self.aiTimeout = aiTimeout
        self.aiGate = aiGate
        self.aiService = aiService
        self.defaultsSuiteName = defaultsSuiteName
        self.cacheTTL = max(0, cacheTTL)
    }

    /// Generates (or returns cached) 2–3 localized insights for the current analytics report.
    func generateInsights(
        report: AnalyticsReport,
        vehicles: [AnalyticsVehicleInput],
        selectedVehicleID: UUID?,
        currencyCode: String,
        language: AppLanguage,
        locale: Locale = .current,
        forceRefresh: Bool = false,
        referenceDate: Date = .now,
        bundle: Bundle = .main
    ) async -> GarageInsightsResult {
        let cacheKey = Self.makeCacheKey(
            period: report.period,
            selectedVehicleID: selectedVehicleID,
            includeTrackSeason: report.includeTrackSeason,
            language: language,
            currencyCode: currencyCode,
            report: report
        )

        if !forceRefresh,
           let cached = loadCachedResult(forKey: cacheKey, referenceDate: referenceDate) {
            return cached
        }

        let targetVehicles: [AnalyticsVehicleInput]
        if let selectedVehicleID {
            targetVehicles = vehicles.filter { $0.id == selectedVehicleID }
        } else {
            targetVehicles = vehicles
        }

        let filteredVehicleName = selectedVehicleID != nil ? targetVehicles.first?.name : nil
        let overdueNames = Self.deduplicatedNames(targetVehicles.flatMap(\.overdueComponentNames))
        let upcomingNames = Self.deduplicatedNames(targetVehicles.flatMap(\.upcomingComponentNames))
        let fallback = Self.fallbackInsights(
            for: report,
            overdueComponentNames: overdueNames,
            currencyCode: currencyCode,
            language: language,
            locale: locale,
            bundle: bundle
        )

        guard case .available = aiService.availability() else {
            return GarageInsightsResult(
                insights: fallback,
                generatedAt: referenceDate,
                isAIGenerated: false,
                cacheKey: cacheKey
            )
        }

        let costPerUnitFormatted: String?
        if let costPerUnit = report.kpis.costPerUnit, let unit = report.kpis.costPerUnitUnit {
            let formattedAmount = OverstintFormatters.currency(
                costPerUnit,
                currencyCode: currencyCode,
                locale: locale
            )
            let unitSymbol = L10n.string(
                unit.shortUnitLocalizationKey,
                language: language,
                bundle: bundle
            )
            costPerUnitFormatted = "\(formattedAmount) / \(unitSymbol)"
        } else {
            costPerUnitFormatted = nil
        }

        let input = GarageInsightsInput(
            periodLabel: L10n.string(report.period.localizationKey, language: language, bundle: bundle),
            vehicleCount: targetVehicles.count,
            filteredVehicleName: filteredVehicleName,
            currencyCode: currencyCode,
            totalSpend: report.kpis.totalSpend,
            ordinarySpend: report.kpis.ordinarySpend,
            unexpectedRepairSpend: report.kpis.unexpectedRepairSpend,
            bureaucracySpend: report.kpis.bureaucracySpend,
            trackSeasonSpend: report.kpis.trackSeasonSpend,
            estimatedSavings: report.kpis.totalEstimatedSavings,
            costPerUnitFormatted: costPerUnitFormatted,
            overdueComponentNames: overdueNames,
            upcomingComponentNames: upcomingNames,
            language: language
        )

        do {
            let service = aiService
            let rawInsights = try await OnDeviceAIRequest.perform(timeout: aiTimeout, gate: aiGate) {
                try await service.generateGarageInsights(input)
            }
            var sanitized = Self.sanitizeInsights(rawInsights, limit: 3)
            guard !sanitized.isEmpty else {
                return GarageInsightsResult(
                    insights: fallback,
                    generatedAt: referenceDate,
                    isAIGenerated: false,
                    cacheKey: cacheKey
                )
            }

            if sanitized.count < 2 {
                for extra in fallback where !sanitized.contains(where: { $0.caseInsensitiveCompare(extra) == .orderedSame }) {
                    sanitized.append(extra)
                    if sanitized.count >= 2 {
                        break
                    }
                }
            }

            let result = GarageInsightsResult(
                insights: sanitized,
                generatedAt: referenceDate,
                isAIGenerated: true,
                cacheKey: cacheKey
            )
            saveCachedResult(result, referenceDate: referenceDate)
            return result
        } catch {
            return GarageInsightsResult(
                insights: fallback,
                generatedAt: referenceDate,
                isAIGenerated: false,
                cacheKey: cacheKey
            )
        }
    }

    /// Removes all cached weekly insights entries from the configured `UserDefaults` store.
    func clearCache() {
        resolvedDefaults().removeObject(forKey: Self.cacheDefaultsKey)
    }

    /// Builds a deterministic cache key encoding filters, language, currency, and KPI spend/count fingerprint.
    static func makeCacheKey(
        period: AnalyticsPeriod,
        selectedVehicleID: UUID?,
        includeTrackSeason: Bool,
        language: AppLanguage,
        currencyCode: String,
        report: AnalyticsReport
    ) -> String {
        let vehicleSegment = selectedVehicleID?.uuidString ?? "all"
        let trackSegment = includeTrackSeason ? "track1" : "track0"
        let normalizedCurrency = currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let kpis = report.kpis
        let cpuCents = kpis.costPerUnit.map { centsValue($0) } ?? -1

        let fingerprintParts: [String] = [
            "v1",
            period.rawValue,
            vehicleSegment,
            trackSegment,
            language.rawValue,
            normalizedCurrency.isEmpty ? "EUR" : normalizedCurrency,
            String(centsValue(kpis.totalSpend)),
            String(centsValue(kpis.ordinarySpend)),
            String(centsValue(kpis.unexpectedRepairSpend)),
            String(centsValue(kpis.bureaucracySpend)),
            String(centsValue(kpis.trackSeasonSpend)),
            String(centsValue(kpis.totalEstimatedSavings)),
            String(cpuCents),
            String(kpis.serviceLogCount),
            String(kpis.unexpectedRepairCount),
            String(kpis.warrantyClaimCount),
            String(kpis.trackDayCount)
        ]

        return fingerprintParts.joined(separator: "|")
    }

    /// Produces 2–3 deterministic, localized insights when Apple Intelligence is unavailable or fails.
    static func fallbackInsights(
        for report: AnalyticsReport,
        overdueComponentNames: [String],
        currencyCode: String,
        language: AppLanguage,
        locale: Locale = .current,
        bundle: Bundle = .main
    ) -> [String] {
        var insights: [String] = []
        let kpis = report.kpis

        // 1. Dominant spend driver or zero-spend baseline.
        if kpis.totalSpend > 0, let topSlice = report.categorySlices.first {
            let categoryName = L10n.string(
                topSlice.category.localizationKey,
                language: language,
                bundle: bundle
            )
            let percentText = formattedPercentage(topSlice.percentage, locale: locale)
            let amountText = OverstintFormatters.currency(
                topSlice.amount,
                currencyCode: currencyCode,
                locale: locale
            )
            insights.append(
                L10n.format(
                    "analytics.insight.dominant_category",
                    language: language,
                    bundle: bundle,
                    categoryName,
                    percentText,
                    amountText
                )
            )
        } else {
            insights.append(
                L10n.string(
                    "analytics.insight.no_spend",
                    language: language,
                    bundle: bundle
                )
            )
        }

        // 2. Overdue maintenance attention, unexpected repair share, or unit cost highlight.
        let uniqueOverdue = deduplicatedNames(overdueComponentNames)
        var includedCostPerUnit = false

        if uniqueOverdue.count == 1, let singleName = uniqueOverdue.first {
            insights.append(
                L10n.format(
                    "analytics.insight.overdue_single",
                    language: language,
                    bundle: bundle,
                    singleName
                )
            )
        } else if uniqueOverdue.count > 1 {
            let listedNames = uniqueOverdue.prefix(2).joined(separator: ", ")
            insights.append(
                L10n.format(
                    "analytics.insight.overdue_multiple",
                    language: language,
                    bundle: bundle,
                    Int64(uniqueOverdue.count),
                    listedNames
                )
            )
        } else if kpis.unexpectedRepairSpend > 0, kpis.totalSpend > 0 {
            let repairShare = (kpis.unexpectedRepairSpend / kpis.totalSpend) * 100.0
            let repairAmountText = OverstintFormatters.currency(
                kpis.unexpectedRepairSpend,
                currencyCode: currencyCode,
                locale: locale
            )
            let repairPercentText = formattedPercentage(repairShare, locale: locale)
            insights.append(
                L10n.format(
                    "analytics.insight.unexpected_repairs",
                    language: language,
                    bundle: bundle,
                    repairAmountText,
                    repairPercentText
                )
            )
        } else if let costPerUnit = kpis.costPerUnit, let unit = kpis.costPerUnitUnit {
            insights.append(
                formattedCostPerUnitInsight(
                    costPerUnit: costPerUnit,
                    unit: unit,
                    currencyCode: currencyCode,
                    language: language,
                    locale: locale,
                    bundle: bundle
                )
            )
            includedCostPerUnit = true
        } else {
            insights.append(
                L10n.string(
                    "analytics.insight.no_overdue",
                    language: language,
                    bundle: bundle
                )
            )
        }

        // 3. DIY/warranty savings, track season share, unit cost, or odometer tracking nudge.
        if kpis.totalEstimatedSavings > 0 {
            let savingsText = OverstintFormatters.currency(
                kpis.totalEstimatedSavings,
                currencyCode: currencyCode,
                locale: locale
            )
            insights.append(
                L10n.format(
                    "analytics.insight.estimated_savings",
                    language: language,
                    bundle: bundle,
                    savingsText
                )
            )
        } else if report.includeTrackSeason, kpis.trackSeasonSpend > 0, kpis.totalSpend > 0 {
            let trackShare = (kpis.trackSeasonSpend / kpis.totalSpend) * 100.0
            let trackAmountText = OverstintFormatters.currency(
                kpis.trackSeasonSpend,
                currencyCode: currencyCode,
                locale: locale
            )
            let trackPercentText = formattedPercentage(trackShare, locale: locale)
            insights.append(
                L10n.format(
                    "analytics.insight.track_share",
                    language: language,
                    bundle: bundle,
                    trackAmountText,
                    trackPercentText
                )
            )
        } else if !includedCostPerUnit, let costPerUnit = kpis.costPerUnit, let unit = kpis.costPerUnitUnit {
            insights.append(
                formattedCostPerUnitInsight(
                    costPerUnit: costPerUnit,
                    unit: unit,
                    currencyCode: currencyCode,
                    language: language,
                    locale: locale,
                    bundle: bundle
                )
            )
        } else if kpis.totalSpend > 0, kpis.costPerUnit == nil {
            insights.append(
                L10n.string(
                    "analytics.insight.log_odometer_tip",
                    language: language,
                    bundle: bundle
                )
            )
        }

        return sanitizeInsights(insights, limit: 3)
    }

    // MARK: - Private Helpers

    private func resolvedDefaults() -> UserDefaults {
        if let defaultsSuiteName, let custom = UserDefaults(suiteName: defaultsSuiteName) {
            return custom
        }
        return .standard
    }

    private func loadCacheDictionary() -> [String: GarageInsightsResult] {
        let defaults = resolvedDefaults()
        guard let data = defaults.data(forKey: Self.cacheDefaultsKey) else {
            return [:]
        }
        let decoder = JSONDecoder()
        return (try? decoder.decode([String: GarageInsightsResult].self, from: data)) ?? [:]
    }

    private func saveCacheDictionary(_ dictionary: [String: GarageInsightsResult]) {
        let defaults = resolvedDefaults()
        let encoder = JSONEncoder()
        if let encoded = try? encoder.encode(dictionary) {
            defaults.set(encoded, forKey: Self.cacheDefaultsKey)
        }
    }

    private func loadCachedResult(forKey key: String, referenceDate: Date) -> GarageInsightsResult? {
        let dictionary = loadCacheDictionary()
        guard let entry = dictionary[key], !entry.insights.isEmpty else {
            return nil
        }
        let age = referenceDate.timeIntervalSince(entry.generatedAt)
        guard age >= 0, age < cacheTTL else {
            return nil
        }
        return entry
    }

    private func saveCachedResult(_ result: GarageInsightsResult, referenceDate: Date) {
        var dictionary = loadCacheDictionary()

        // Evict expired entries before persisting.
        dictionary = dictionary.filter { _, entry in
            let age = referenceDate.timeIntervalSince(entry.generatedAt)
            return age >= 0 && age < cacheTTL
        }

        dictionary[result.cacheKey] = result

        if dictionary.count > Self.maxCachedEntries {
            let newestKeys = dictionary
                .sorted { $0.value.generatedAt > $1.value.generatedAt }
                .prefix(Self.maxCachedEntries)
                .map(\.key)
            let retainedSet = Set(newestKeys)
            dictionary = dictionary.filter { retainedSet.contains($0.key) }
        }

        saveCacheDictionary(dictionary)
    }

    private static func formattedCostPerUnitInsight(
        costPerUnit: Double,
        unit: UsageUnit,
        currencyCode: String,
        language: AppLanguage,
        locale: Locale,
        bundle: Bundle
    ) -> String {
        let cpuText = OverstintFormatters.currency(
            costPerUnit,
            currencyCode: currencyCode,
            locale: locale
        )
        let unitSymbol = L10n.string(
            unit.shortUnitLocalizationKey,
            language: language,
            bundle: bundle
        )
        return L10n.format(
            "analytics.insight.cost_per_unit",
            language: language,
            bundle: bundle,
            cpuText,
            unitSymbol
        )
    }

    private static func formattedPercentage(_ percentage: Double, locale: Locale) -> String {
        let ratio = max(0, percentage) / 100.0
        return ratio.formatted(
            .percent
                .precision(.fractionLength(0))
                .locale(locale)
        )
    }

    private static func centsValue(_ amount: Double) -> Int64 {
        guard amount.isFinite else { return 0 }
        return Int64((amount * 100.0).rounded())
    }

    private static func deduplicatedNames(_ rawNames: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in rawNames {
            guard let cleaned = AIParsingHelpers.sanitizedOptionalText(raw) else { continue }
            let key = cleaned.lowercased()
            if seen.insert(key).inserted {
                result.append(cleaned)
            }
        }
        return result
    }

    private static func sanitizeInsights(_ rawInsights: [String], limit: Int) -> [String] {
        var seen: Set<String> = []
        var sanitized: [String] = []
        for raw in rawInsights {
            guard let cleaned = AIParsingHelpers.sanitizedOptionalText(raw) else { continue }
            let key = cleaned.lowercased()
            guard seen.insert(key).inserted else { continue }
            sanitized.append(cleaned)
            if sanitized.count == limit {
                break
            }
        }
        return sanitized
    }
}
