import Foundation

/// Pure-Swift domain engine handling Italian 4+2y vehicle inspection scheduling,
/// road bureaucracy suppression for `.trackOnly` vehicles, insurance policy pause/resume,
/// and dual-constraint (date + usage counter) warranty verification.
public enum BureaucracyEngine: Sendable {
    /// Immutable value-type blueprint for generating a `DocumentDeadline`.
    public struct DeadlineDraft: Sendable, Hashable {
        public var kind: DeadlineKind
        public var title: String
        public var expiryDate: Date
        public var recurrenceMonths: Int?
        public var notifyDaysBefore: [Int]

        /// Creates a deadline draft blueprint.
        public init(
            kind: DeadlineKind,
            title: String,
            expiryDate: Date,
            recurrenceMonths: Int? = nil,
            notifyDaysBefore: [Int] = [30, 7]
        ) {
            self.kind = kind
            self.title = title
            self.expiryDate = expiryDate
            self.recurrenceMonths = recurrenceMonths
            self.notifyDaysBefore = notifyDaysBefore
        }
    }

    /// Result of resuming a suspended insurance policy, preserving accumulated suspension days.
    public struct PolicyResumeProposal: Sendable, Hashable {
        public let suspendedDays: Int
        public let proposedExpiryDate: Date
        public let newTotalSuspendedDays: Int

        /// Creates a resume proposal containing the extension days and revised expiry date.
        public init(
            suspendedDays: Int,
            proposedExpiryDate: Date,
            newTotalSuspendedDays: Int
        ) {
            self.suspendedDays = suspendedDays
            self.proposedExpiryDate = proposedExpiryDate
            self.newTotalSuspendedDays = newTotalSuspendedDays
        }
    }

    /// Pure `Sendable` snapshot of a warranty deadline used for thread-safe coverage checks.
    public struct WarrantySnapshot: Sendable, Hashable {
        public var kind: DeadlineKind
        public var expiryDate: Date
        public var counterLimit: Double?

        /// Creates a warranty snapshot.
        public init(
            kind: DeadlineKind,
            expiryDate: Date,
            counterLimit: Double? = nil
        ) {
            self.kind = kind
            self.expiryDate = expiryDate
            self.counterLimit = counterLimit
        }
    }

    /// Evaluation result describing whether a warranty remains valid by both date and usage limit.
    public struct WarrantyStatus: Sendable, Hashable {
        public let isCovered: Bool
        public let expiredByDate: Bool
        public let expiredByUsage: Bool
        public let daysRemaining: Int?
        public let usageRemaining: Double?

        /// Creates a warranty coverage evaluation status.
        public init(
            isCovered: Bool,
            expiredByDate: Bool,
            expiredByUsage: Bool,
            daysRemaining: Int?,
            usageRemaining: Double?
        ) {
            self.isCovered = isCovered
            self.expiredByDate = expiredByDate
            self.expiredByUsage = expiredByUsage
            self.daysRemaining = daysRemaining
            self.usageRemaining = usageRemaining
        }
    }

    /// Result of computing an inspection or road tax due date from the registration date.
    /// `.pastDue` means the theoretical due date is before today: the UI must ask whether it was done.
    public enum ScheduledDueDate: Sendable, Hashable {
        case upcoming(Date)
        case pastDue(Date)

        /// The due date carried by either case.
        public var date: Date {
            switch self {
            case .upcoming(let date): date
            case .pastDue(let date): date
            }
        }

        /// `true` when the due date is before the start of the reference day.
        public var isPastDue: Bool {
            if case .pastDue = self { return true }
            return false
        }
    }

    /// Answer to "Was the deadline due on X done / paid?".
    public enum PastDueChoice: String, Sendable, Hashable, CaseIterable {
        case done
        case notDone
    }

    // MARK: - Road Bureaucracy Suppression & Defaults

    /// Returns `true` when road-legal deadlines (inspection, insurance, road tax) apply to the usage mode.
    public static func shouldGenerateRoadDeadlines(for mode: TrackUsageMode) -> Bool {
        mode != .trackOnly
    }

    /// Builds default road bureaucracy drafts according to `trackUsageMode` and optional registration date.
    /// Always returns an empty list for `.trackOnly` vehicles.
    public static func defaultRoadDeadlineDrafts(
        registrationDate: Date?,
        trackUsageMode: TrackUsageMode,
        referenceDate: Date = .now,
        language: AppLanguage? = nil,
        bundle: Bundle = .main,
        calendar: Calendar = .current,
        includeInsurance: Bool = false,
        includeRoadTax: Bool = false
    ) -> [DeadlineDraft] {
        guard shouldGenerateRoadDeadlines(for: trackUsageMode) else {
            return []
        }

        var drafts: [DeadlineDraft] = []

        if let registrationDate {
            drafts.append(
                inspectionDraft(
                    registrationDate: registrationDate,
                    referenceDate: referenceDate,
                    language: language,
                    bundle: bundle,
                    calendar: calendar
                )
            )
        }

        if includeInsurance {
            let baseDay = calendar.startOfDay(for: referenceDate)
            let defaultInsuranceExpiry = calendar.date(byAdding: .year, value: 1, to: baseDay) ?? baseDay
            drafts.append(
                insuranceDraft(
                    expiryDate: defaultInsuranceExpiry,
                    language: language,
                    bundle: bundle
                )
            )
        }

        if includeRoadTax {
            let nextTaxDate = roadTaxSchedule(
                registrationDate: registrationDate ?? referenceDate,
                referenceDate: referenceDate,
                calendar: calendar
            ).date
            drafts.append(
                roadTaxDraft(
                    expiryDate: nextTaxDate,
                    language: language,
                    bundle: bundle
                )
            )
        }

        return drafts
    }

    /// Creates a localized periodic inspection draft using the Italian 4+2y end-of-month rule.
    public static func inspectionDraft(
        registrationDate: Date,
        referenceDate: Date = .now,
        language: AppLanguage? = nil,
        bundle: Bundle = .main,
        calendar: Calendar = .current
    ) -> DeadlineDraft {
        DeadlineDraft(
            kind: .revisione,
            title: L10n.string("bureaucracy.title.inspection", language: language, bundle: bundle),
            expiryDate: inspectionSchedule(registrationDate: registrationDate, referenceDate: referenceDate, calendar: calendar).date,
            recurrenceMonths: 24,
            notifyDaysBefore: [30, 7]
        )
    }

    /// Creates a localized vehicle insurance draft.
    public static func insuranceDraft(
        expiryDate: Date,
        recurrenceMonths: Int? = 12,
        notifyDaysBefore: [Int] = [30, 7],
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> DeadlineDraft {
        DeadlineDraft(
            kind: .assicurazione,
            title: L10n.string("bureaucracy.title.insurance", language: language, bundle: bundle),
            expiryDate: expiryDate,
            recurrenceMonths: recurrenceMonths,
            notifyDaysBefore: notifyDaysBefore
        )
    }

    /// Creates a localized road tax draft.
    public static func roadTaxDraft(
        expiryDate: Date,
        recurrenceMonths: Int? = 12,
        notifyDaysBefore: [Int] = [30, 7],
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> DeadlineDraft {
        DeadlineDraft(
            kind: .bollo,
            title: L10n.string("bureaucracy.title.road_tax", language: language, bundle: bundle),
            expiryDate: expiryDate,
            recurrenceMonths: recurrenceMonths,
            notifyDaysBefore: notifyDaysBefore
        )
    }

    /// Creates a localized warranty deadline draft.
    public static func warrantyDraft(
        kind: DeadlineKind = .warrantyManufacturer,
        expiryDate: Date,
        notifyDaysBefore: [Int] = [30, 7],
        language: AppLanguage? = nil,
        bundle: Bundle = .main
    ) -> DeadlineDraft {
        let key: String = switch kind {
        case .warrantyManufacturer: "bureaucracy.title.warranty_manufacturer"
        case .warrantyExtended: "bureaucracy.title.warranty_extended"
        default: kind.localizationKey
        }
        return DeadlineDraft(
            kind: kind,
            title: L10n.string(key, language: language, bundle: bundle),
            expiryDate: expiryDate,
            recurrenceMonths: nil,
            notifyDaysBefore: notifyDaysBefore
        )
    }

    // MARK: - Italian 4+2y Inspection Rule

    /// Returns midnight on the last calendar day of `date`'s month, handling leap years accurately.
    public static func endOfMonth(for date: Date, calendar: Calendar = .current) -> Date {
        let normalized = calendar.startOfDay(for: date)
        guard let monthRange = calendar.range(of: .day, in: .month, for: normalized),
              let lastDay = monthRange.last else {
            return normalized
        }
        var components = calendar.dateComponents([.year, .month], from: normalized)
        components.day = lastDay
        return calendar.date(from: components) ?? normalized
    }

    /// Computes the first mandatory inspection deadline (+4 years, end of month) from `registrationDate`.
    public static func firstInspectionDate(
        registrationDate: Date,
        calendar: Calendar = .current
    ) -> Date {
        let start = calendar.startOfDay(for: registrationDate)
        let fourYearsLater = calendar.date(byAdding: .year, value: 4, to: start) ?? start
        return endOfMonth(for: fourYearsLater, calendar: calendar)
    }

    /// Computes the next renewal inspection deadline (+`recurrenceMonths`, end of month).
    public static func nextRenewalInspectionDate(
        from previousInspectionDate: Date,
        recurrenceMonths: Int = 24,
        calendar: Calendar = .current
    ) -> Date {
        let start = calendar.startOfDay(for: previousInspectionDate)
        let advanced = calendar.date(byAdding: .month, value: recurrenceMonths, to: start) ?? start
        return endOfMonth(for: advanced, calendar: calendar)
    }

    // MARK: - Due Date Schedules (past-due aware)

    /// Inspection chain: first = end of month (registration + 4 years), then + 24 months (end of month).
    /// Returns `.upcoming(first)` when the first inspection is today or later. Otherwise returns
    /// `.pastDue` with the LATEST chain date that is still before today. Never rolls past it silently.
    public static func inspectionSchedule(
        registrationDate: Date,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ScheduledDueDate {
        let today = calendar.startOfDay(for: referenceDate)
        var candidate = firstInspectionDate(registrationDate: registrationDate, calendar: calendar)
        if calendar.startOfDay(for: candidate) >= today {
            return .upcoming(candidate)
        }
        while true {
            let next = nextRenewalInspectionDate(from: candidate, recurrenceMonths: 24, calendar: calendar)
            if next <= candidate || calendar.startOfDay(for: next) >= today {
                break
            }
            candidate = next
        }
        return .pastDue(candidate)
    }

    /// Last day to pay a road tax due in `dueDate`'s month: the end of the FOLLOWING month.
    /// 30 Nov 2026 -> 31 Dec 2026; 31 Dec 2026 -> 31 Jan 2027; 31 Jan 2028 -> 29 Feb 2028.
    public static func roadTaxPaymentDeadline(
        dueDate: Date,
        calendar: Calendar = .current
    ) -> Date {
        let day = calendar.startOfDay(for: dueDate)
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: day)) ?? day
        let nextMonthStart = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
        return endOfMonth(for: nextMonthStart, calendar: calendar)
    }

    /// Date that drives overdue status, colours, dashboard buckets and reminders.
    /// Road tax: its payment deadline; every other kind: `expiryDate` itself.
    /// The stored `expiryDate` is never changed by this rule.
    public static func statusDate(
        kind: DeadlineKind,
        expiryDate: Date,
        calendar: Calendar = .current
    ) -> Date {
        switch kind {
        case .bollo:
            return roadTaxPaymentDeadline(dueDate: expiryDate, calendar: calendar)
        case .revisione, .assicurazione, .warrantyManufacturer, .warrantyExtended, .custom:
            return expiryDate
        }
    }

    /// `.pastDue(dueDate)` when the status date of `kind` is before the start of the reference day,
    /// otherwise `.upcoming(dueDate)`.
    public static func scheduleForDueDate(
        kind: DeadlineKind,
        dueDate: Date,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ScheduledDueDate {
        let today = calendar.startOfDay(for: referenceDate)
        let statusDay = calendar.startOfDay(for: statusDate(kind: kind, expiryDate: dueDate, calendar: calendar))
        return statusDay < today ? .pastDue(dueDate) : .upcoming(dueDate)
    }

    /// Road tax (bollo): due at the end of the registration month, every year, payable until the end
    /// of the following month. Returns the LATEST due month that has already started (this year's if
    /// its month has begun, otherwise last year's), so an unpaid one is never skipped. The registration
    /// year itself is paid at registration, so the first due date is one year after registration.
    /// `.pastDue` only when the payment deadline is before today.
    public static func roadTaxSchedule(
        registrationDate: Date,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> ScheduledDueDate {
        let registrationYear = calendar.component(.year, from: registrationDate)
        let registrationMonth = calendar.component(.month, from: registrationDate)
        let referenceYear = calendar.component(.year, from: referenceDate)
        let referenceMonth = calendar.component(.month, from: referenceDate)
        let latestStartedYear = registrationMonth <= referenceMonth ? referenceYear : referenceYear - 1
        let dueYear = max(latestStartedYear, registrationYear + 1)
        let fallback = calendar.startOfDay(for: referenceDate)
        let monthStart = calendar.date(from: DateComponents(year: dueYear, month: registrationMonth, day: 1)) ?? fallback
        let due = endOfMonth(for: monthStart, calendar: calendar)
        return scheduleForDueDate(kind: .bollo, dueDate: due, referenceDate: referenceDate, calendar: calendar)
    }

    /// Next inspection after an inspection done on `completionDate`: end of month (completion + 24 months).
    public static func nextInspectionDate(
        afterCompletionOn completionDate: Date,
        calendar: Calendar = .current
    ) -> Date {
        nextRenewalInspectionDate(from: completionDate, recurrenceMonths: 24, calendar: calendar)
    }

    /// Next road tax after paying the one due on `dueDate`: end of month (due + 12 months).
    public static func nextRoadTaxDate(
        afterPaying dueDate: Date,
        calendar: Calendar = .current
    ) -> Date {
        nextRenewalInspectionDate(from: dueDate, recurrenceMonths: 12, calendar: calendar)
    }

    /// Date to save for a scheduled inspection / road tax given the user's answer.
    /// - `.upcoming(d)` -> d
    /// - `.pastDue(d)` with nil or `.notDone` -> d (kept, shown as overdue; never skipped; for road tax "past due" means after the payment deadline)
    /// - `.pastDue(d)` with `.done` -> inspection: next after `completionDate`; road tax: next after d
    public static func resolveDueDate(
        kind: DeadlineKind,
        schedule: ScheduledDueDate,
        choice: PastDueChoice?,
        completionDate: Date,
        calendar: Calendar = .current
    ) -> Date {
        switch schedule {
        case .upcoming(let date):
            return date
        case .pastDue(let date):
            guard choice == .done else { return date }
            switch kind {
            case .revisione:
                return nextInspectionDate(afterCompletionOn: completionDate, calendar: calendar)
            case .bollo:
                return nextRoadTaxDate(afterPaying: date, calendar: calendar)
            case .assicurazione, .warrantyManufacturer, .warrantyExtended, .custom:
                return date
            }
        }
    }

    /// "Mark as Done / Paid / Renewed" rule. Returns nil when `recurrenceMonths` is nil or <= 0,
    /// and always for warranty kinds.
    /// - revisione: end of month (completedOn + recurrenceMonths)
    /// - bollo: end of month (currentExpiryDate + recurrenceMonths), anchored to the due month, not the payment day
    /// - assicurazione / custom: currentExpiryDate + recurrenceMonths (same day, calendar-clamped)
    public static func nextDueDateAfterCompletion(
        kind: DeadlineKind,
        currentExpiryDate: Date,
        completedOn: Date,
        recurrenceMonths: Int?,
        calendar: Calendar = .current
    ) -> Date? {
        guard let months = recurrenceMonths, months > 0 else { return nil }
        switch kind {
        case .revisione:
            return nextRenewalInspectionDate(from: completedOn, recurrenceMonths: months, calendar: calendar)
        case .bollo:
            return nextRenewalInspectionDate(from: currentExpiryDate, recurrenceMonths: months, calendar: calendar)
        case .assicurazione, .custom:
            return calendar.date(byAdding: .month, value: months, to: currentExpiryDate)
        case .warrantyManufacturer, .warrantyExtended:
            return nil
        }
    }

    // MARK: - Road Tax Receipts

    /// A road tax receipt placed on the yearly due chain: the due date it settles and the next one.
    public struct RoadTaxReceiptOutcome: Sendable, Hashable {
        /// End of the due month in the settled year.
        public let settledDueDate: Date
        /// End of the due month one year later (same result as "Mark as Paid" on `settledDueDate`).
        public let nextDueDate: Date

        public init(settledDueDate: Date, nextDueDate: Date) {
            self.settledDueDate = settledDueDate
            self.nextDueDate = nextDueDate
        }
    }

    /// Months before the due month in which a payment still counts as an early payment of that year.
    public static let roadTaxEarlyPaymentMonths = 2

    /// Road tax due month (1...12). ALWAYS the first registration month when a registration date exists;
    /// otherwise the month of the recorded due date; nil when neither is known.
    public static func roadTaxDueMonth(
        registrationDate: Date?,
        recordedDueDate: Date?,
        calendar: Calendar = .current
    ) -> Int? {
        if let registrationDate {
            return calendar.component(.month, from: registrationDate)
        }
        if let recordedDueDate {
            return calendar.component(.month, from: recordedDueDate)
        }
        return nil
    }

    /// Which year a road tax paid on `paymentDate` settles. The due month never changes: a payment from
    /// `roadTaxEarlyPaymentMonths` months before the due month until 10 months after its start settles that
    /// year (on time, within the end-of-following-month window, or late); an earlier payment settles the
    /// previous year. Due month November: 1 Sep 2026 ... 31 Aug 2027 -> 30 Nov 2026, next 30 Nov 2027.
    /// Returns nil when `dueMonth` is not 1...12.
    public static func roadTaxReceiptOutcome(
        paymentDate: Date,
        dueMonth: Int,
        calendar: Calendar = .current
    ) -> RoadTaxReceiptOutcome? {
        guard (1...12).contains(dueMonth) else { return nil }
        let paymentYear = calendar.component(.year, from: paymentDate)
        let paymentMonth = calendar.component(.month, from: paymentDate)
        let shifted = paymentMonth - dueMonth + roadTaxEarlyPaymentMonths
        let yearOffset = shifted >= 0 ? shifted / 12 : -((-shifted + 11) / 12)
        guard let monthStart = calendar.date(
            from: DateComponents(year: paymentYear + yearOffset, month: dueMonth, day: 1)
        ) else {
            return nil
        }
        let settled = endOfMonth(for: monthStart, calendar: calendar)
        return RoadTaxReceiptOutcome(
            settledDueDate: settled,
            nextDueDate: nextRoadTaxDate(afterPaying: settled, calendar: calendar)
        )
    }

    // MARK: - Insurance Pause / Resume

    /// Computes how many whole calendar days a policy was suspended and proposes the extended expiry date.
    public static func proposePolicyResume(
        currentExpiryDate: Date,
        suspendedAt: Date,
        resumeDate: Date,
        previousTotalSuspendedDays: Int,
        calendar: Calendar = .current
    ) -> PolicyResumeProposal {
        let startDay = calendar.startOfDay(for: suspendedAt)
        let endDay = calendar.startOfDay(for: resumeDate)
        let dayDiff = calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0
        let suspendedDays = max(0, dayDiff)
        let proposedExpiryDate = calendar.date(
            byAdding: .day,
            value: suspendedDays,
            to: currentExpiryDate
        ) ?? currentExpiryDate
        let newTotalSuspendedDays = max(0, previousTotalSuspendedDays) + suspendedDays

        return PolicyResumeProposal(
            suspendedDays: suspendedDays,
            proposedExpiryDate: proposedExpiryDate,
            newTotalSuspendedDays: newTotalSuspendedDays
        )
    }

    // MARK: - Warranty Coverage Verification

    /// Evaluates whether a warranty is active based on both calendar expiry and optional counter limit.
    public static func evaluateWarranty(
        expiryDate: Date,
        counterLimit: Double?,
        currentCounter: Double,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> WarrantyStatus {
        let referenceDay = calendar.startOfDay(for: referenceDate)
        let expiryDay = calendar.startOfDay(for: expiryDate)

        let expiredByDate = referenceDay > expiryDay
        let expiredByUsage = counterLimit.map { currentCounter > $0 } ?? false
        let isCovered = !expiredByDate && !expiredByUsage

        let daysRemaining = calendar.dateComponents([.day], from: referenceDay, to: expiryDay)
            .day
            .map { max(0, $0) }
        let usageRemaining = counterLimit.map { max(0.0, $0 - currentCounter) }

        return WarrantyStatus(
            isCovered: isCovered,
            expiredByDate: expiredByDate,
            expiredByUsage: expiredByUsage,
            daysRemaining: daysRemaining,
            usageRemaining: usageRemaining
        )
    }

    /// Returns `true` if at least one manufacturer or extended warranty snapshot is currently active.
    public static func hasActiveWarranty(
        snapshots: [WarrantySnapshot],
        currentCounter: Double,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> Bool {
        snapshots
            .filter { $0.kind == .warrantyManufacturer || $0.kind == .warrantyExtended }
            .contains { snapshot in
                evaluateWarranty(
                    expiryDate: snapshot.expiryDate,
                    counterLimit: snapshot.counterLimit,
                    currentCounter: currentCounter,
                    referenceDate: referenceDate,
                    calendar: calendar
                ).isCovered
            }
    }
}

// MARK: - SwiftData @Model Adapters

extension BureaucracyEngine.WarrantySnapshot {
    /// Creates a `WarrantySnapshot` from a SwiftData `DocumentDeadline` model.
    init(deadline: DocumentDeadline) {
        self.init(
            kind: deadline.kind,
            expiryDate: deadline.expiryDate,
            counterLimit: deadline.counterLimit
        )
    }
}

extension BureaucracyEngine {
    /// Instantiates a SwiftData `DocumentDeadline` from a pure `DeadlineDraft`.
    static func makeDeadline(
        from draft: DeadlineDraft,
        vehicle: Vehicle? = nil,
        counterLimit: Double? = nil
    ) -> DocumentDeadline {
        DocumentDeadline(
            vehicle: vehicle,
            kind: draft.kind,
            title: draft.title,
            expiryDate: draft.expiryDate,
            counterLimit: counterLimit,
            recurrenceMonths: draft.recurrenceMonths,
            notifyDaysBefore: draft.notifyDaysBefore
        )
    }

    /// Marks an active insurance deadline as suspended without overwriting an existing suspension timestamp.
    static func pausePolicy(deadline: DocumentDeadline, at suspendedAt: Date = .now) {
        guard !deadline.isSuspended else { return }
        deadline.isSuspended = true
        deadline.suspendedAt = suspendedAt
    }

    /// Resumes a suspended insurance deadline, applying the proposed (or user-adjusted) expiry date.
    @discardableResult
    static func resumePolicy(
        deadline: DocumentDeadline,
        at resumeDate: Date = .now,
        customExpiryDate: Date? = nil,
        calendar: Calendar = .current
    ) -> PolicyResumeProposal? {
        guard deadline.isSuspended, let suspendedAt = deadline.suspendedAt else {
            return nil
        }

        let proposal = proposePolicyResume(
            currentExpiryDate: deadline.expiryDate,
            suspendedAt: suspendedAt,
            resumeDate: resumeDate,
            previousTotalSuspendedDays: deadline.totalSuspendedDays,
            calendar: calendar
        )

        deadline.isSuspended = false
        deadline.suspendedAt = nil
        deadline.totalSuspendedDays = proposal.newTotalSuspendedDays
        deadline.expiryDate = customExpiryDate ?? proposal.proposedExpiryDate

        return proposal
    }

    /// Applies "Mark as Done / Paid / Renewed" to a deadline: moves `expiryDate` to
    /// `customNextDueDate` when given, otherwise to `nextDueDateAfterCompletion`.
    /// Returns the new expiry date, or nil (deadline unchanged) when no next date exists.
    /// Attached documents are not touched.
    @discardableResult
    static func markCompleted(
        deadline: DocumentDeadline,
        completedOn: Date,
        customNextDueDate: Date? = nil,
        calendar: Calendar = .current
    ) -> Date? {
        let proposed = nextDueDateAfterCompletion(
            kind: deadline.kind,
            currentExpiryDate: deadline.expiryDate,
            completedOn: completedOn,
            recurrenceMonths: deadline.recurrenceMonths,
            calendar: calendar
        )
        guard let next = customNextDueDate ?? proposed else { return nil }
        deadline.expiryDate = next
        return next
    }

    /// Evaluates warranty coverage for a `DocumentDeadline` model at `currentCounter`.
    static func evaluateWarranty(
        deadline: DocumentDeadline,
        currentCounter: Double,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> WarrantyStatus {
        evaluateWarranty(
            expiryDate: deadline.expiryDate,
            counterLimit: deadline.counterLimit,
            currentCounter: currentCounter,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    /// Returns `true` if any manufacturer or extended warranty in `deadlines` is currently valid.
    static func hasActiveWarranty(
        deadlines: [DocumentDeadline],
        currentCounter: Double,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> Bool {
        hasActiveWarranty(
            snapshots: deadlines.map(WarrantySnapshot.init(deadline:)),
            currentCounter: currentCounter,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }
}
