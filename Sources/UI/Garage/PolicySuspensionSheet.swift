import SwiftData
import SwiftUI

/// Sheet allowing the user to pause an active `.assicurazione` insurance policy or resume a
/// suspended policy with live `BureaucracyEngine` expiry extension preview and manual override.
struct PolicySuspensionSheet: View {
    @Bindable var deadline: DocumentDeadline

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(AppPreferences.self) private var preferences: AppPreferences?

    @State private var selectedPauseDate: Date = .now
    @State private var resumeDate: Date = .now
    @State private var useCustomDate: Bool = false
    @State private var customExpiryDate: Date = .now
    @State private var hasInitialized: Bool = false
    @State private var hasManuallyEditedCustomDate: Bool = false
    @State private var isShowingSaveError: Bool = false
    @State private var saveErrorMessage: String = ""
    @State private var saveSuccessToken: Int = 0

    private var activeLanguage: AppLanguage {
        L10n.activeAppLanguage(locale: locale)
    }

    private var trimmedProviderName: String? {
        guard let raw = deadline.providerName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private var trimmedPolicyNumber: String? {
        guard let raw = deadline.policyOrContractNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private var minimumResumeDate: Date {
        deadline.suspendedAt ?? .distantPast
    }

    private var currentProposal: BureaucracyEngine.PolicyResumeProposal {
        BureaucracyEngine.proposePolicyResume(
            currentExpiryDate: deadline.expiryDate,
            suspendedAt: deadline.suspendedAt ?? resumeDate,
            resumeDate: resumeDate,
            previousTotalSuspendedDays: deadline.totalSuspendedDays,
            calendar: calendar
        )
    }

    private var customExpiryDateBinding: Binding<Date> {
        Binding(
            get: { customExpiryDate },
            set: { newValue in
                hasManuallyEditedCustomDate = true
                customExpiryDate = newValue
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                policySummarySection

                if deadline.isSuspended {
                    resumeConfigurationSection
                    resumePreviewSection
                } else {
                    pauseConfigurationSection
                }
            }
            .navigationTitle(
                L10n.string(
                    deadline.isSuspended ? "policy.nav_title.resume" : "policy.nav_title.pause",
                    language: activeLanguage
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: activeLanguage)) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(
                        L10n.string(
                            deadline.isSuspended ? "policy.resume.confirm_action" : "policy.pause.confirm_action",
                            language: activeLanguage
                        )
                    ) {
                        if deadline.isSuspended {
                            confirmResume()
                        } else {
                            confirmPause()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear(perform: initializeDatesIfNeeded)
            .onChange(of: resumeDate) { _, _ in
                guard deadline.isSuspended, !hasManuallyEditedCustomDate else { return }
                customExpiryDate = currentProposal.proposedExpiryDate
            }
            .onChange(of: useCustomDate) { _, isEnabled in
                guard deadline.isSuspended, !isEnabled else { return }
                hasManuallyEditedCustomDate = false
                customExpiryDate = currentProposal.proposedExpiryDate
            }
            .alert(
                L10n.string("policy.save_error.title", language: activeLanguage),
                isPresented: $isShowingSaveError
            ) {
                Button(L10n.string("common.ok", language: activeLanguage), role: .cancel) {}
            } message: {
                Text(saveErrorMessage)
            }
        }
        .sensoryFeedback(.success, trigger: saveSuccessToken)
    }

    // MARK: - Sections

    private var policySummarySection: some View {
        Section(L10n.string("policy.section.details", language: activeLanguage)) {
            HStack(spacing: OverstintSpacing.sm) {
                Text(deadline.title)
                    .font(.headline)
                Spacer()
                OverstintPillBadge(
                    titleKey: deadline.isSuspended ? "policy.status.suspended" : "policy.status.active",
                    systemImage: deadline.isSuspended ? "pause.circle.fill" : "checkmark.shield.fill",
                    tint: deadline.isSuspended ? .orange : .green
                )
            }

            LabeledContent(
                L10n.string("policy.field.current_expiry", language: activeLanguage),
                value: formattedDate(deadline.expiryDate)
            )

            if let providerName = trimmedProviderName {
                LabeledContent(
                    L10n.string("policy.field.provider", language: activeLanguage),
                    value: providerName
                )
            }

            if let policyNumber = trimmedPolicyNumber {
                LabeledContent(
                    L10n.string("policy.field.policy_number", language: activeLanguage),
                    value: policyNumber
                )
            }

            if deadline.totalSuspendedDays > 0 || deadline.isSuspended {
                LabeledContent(
                    L10n.string("policy.field.prior_suspended_days", language: activeLanguage),
                    value: formattedDaysCount(deadline.totalSuspendedDays)
                )
            }
        }
    }

    private var pauseConfigurationSection: some View {
        Section {
            DatePicker(
                L10n.string("policy.pause.date_label", language: activeLanguage),
                selection: $selectedPauseDate,
                displayedComponents: .date
            )
        } header: {
            Text(L10n.string("policy.pause.section", language: activeLanguage))
        } footer: {
            Text(L10n.string("policy.pause.explanation", language: activeLanguage))
        }
    }

    private var resumeConfigurationSection: some View {
        Section(L10n.string("policy.resume.section", language: activeLanguage)) {
            if let suspendedAt = deadline.suspendedAt {
                LabeledContent(
                    L10n.string("policy.resume.suspended_since", language: activeLanguage),
                    value: formattedDate(suspendedAt)
                )
            }

            DatePicker(
                L10n.string("policy.resume.date_label", language: activeLanguage),
                selection: $resumeDate,
                in: minimumResumeDate...,
                displayedComponents: .date
            )
        }
    }

    private var resumePreviewSection: some View {
        let proposal = currentProposal

        return Section {
            LabeledContent(
                L10n.string("policy.resume.days_added", language: activeLanguage)
            ) {
                Text(
                    L10n.format(
                        "policy.days_added_format",
                        language: activeLanguage,
                        Int64(proposal.suspendedDays)
                    )
                )
                .fontWeight(.semibold)
                .foregroundStyle(.blue)
                .monospacedDigit()
            }

            LabeledContent(
                L10n.string("policy.resume.total_suspended_days", language: activeLanguage)
            ) {
                Text(formattedDaysCount(proposal.newTotalSuspendedDays))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            LabeledContent(
                L10n.string("policy.resume.proposed_expiry", language: activeLanguage)
            ) {
                Text(formattedDate(proposal.proposedExpiryDate))
                    .fontWeight(.semibold)
                    .foregroundStyle(.green)
            }

            Toggle(
                L10n.string("policy.resume.custom_expiry_toggle", language: activeLanguage),
                isOn: $useCustomDate
            )

            if useCustomDate {
                DatePicker(
                    L10n.string("policy.resume.custom_expiry_label", language: activeLanguage),
                    selection: customExpiryDateBinding,
                    displayedComponents: .date
                )

                if hasManuallyEditedCustomDate {
                    Button(L10n.string("policy.resume.reset_proposed", language: activeLanguage)) {
                        hasManuallyEditedCustomDate = false
                        customExpiryDate = proposal.proposedExpiryDate
                    }
                    .font(.subheadline)
                }
            }
        } header: {
            Text(L10n.string("policy.resume.preview_section", language: activeLanguage))
        } footer: {
            if useCustomDate {
                Text(L10n.string("policy.resume.custom_expiry_hint", language: activeLanguage))
            }
        }
    }

    // MARK: - Helpers & Actions

    private func initializeDatesIfNeeded() {
        guard !hasInitialized else { return }
        hasInitialized = true

        let now = Date.now
        selectedPauseDate = now

        if deadline.isSuspended {
            let clampedResume = max(now, deadline.suspendedAt ?? now)
            resumeDate = clampedResume
            let initialProposal = BureaucracyEngine.proposePolicyResume(
                currentExpiryDate: deadline.expiryDate,
                suspendedAt: deadline.suspendedAt ?? clampedResume,
                resumeDate: clampedResume,
                previousTotalSuspendedDays: deadline.totalSuspendedDays,
                calendar: calendar
            )
            customExpiryDate = initialProposal.proposedExpiryDate
        }
    }

    private func confirmPause() {
        BureaucracyEngine.pausePolicy(deadline: deadline, at: selectedPauseDate)
        saveAndDismiss()
    }

    private func confirmResume() {
        BureaucracyEngine.resumePolicy(
            deadline: deadline,
            at: resumeDate,
            customExpiryDate: useCustomDate ? customExpiryDate : nil,
            calendar: calendar
        )
        saveAndDismiss()
    }

    private func saveAndDismiss() {
        do {
            try modelContext.save()
            NotificationScheduler.triggerReschedule(
                in: modelContext,
                preferences: preferences,
                language: activeLanguage
            )
            saveSuccessToken += 1
            dismiss()
        } catch {
            saveErrorMessage = L10n.string("policy.save_error.message", language: activeLanguage)
            isShowingSaveError = true
        }
    }

    private func formattedDate(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted)
                .locale(locale)
        )
    }

    private func formattedDaysCount(_ days: Int) -> String {
        L10n.format(
            "policy.days_count_format",
            language: activeLanguage,
            Int64(max(0, days))
        )
    }
}
