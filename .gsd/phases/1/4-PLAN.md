---
phase: 1
plan: 4
wave: 2
depends_on:
  - "1"
files_modified:
  - Sources/Models/ServiceLog.swift
  - Sources/Models/TrackDay.swift
  - Sources/Models/TrackSession.swift
  - Sources/Models/VehicleSetup.swift
  - Sources/Models/TrackChecklist.swift
autonomous: true
gap_closure: false
must_haves:
  truths:
    - "ServiceLog supports 3-in-1 Ordinary, Unexpected Repair, and Warranty interventions with batch resetComponentIDs and cascade MediaAttachments"
    - "TrackDay and TrackSession model circuit days, idempotent multiplierApplied flag, session tire pressures, manual best lap seconds, heat cycle toggle, and attachments"
    - "VehicleSetup models Road Baseline and circuit setups (suspension clicks/turns/mm, cold/hot bar pressures, gearing, electronics)"
    - "TrackChecklist and ChecklistItem model localized Pre-Track and Post-Track checklists with Nm torque specifications"
  artifacts:
    - "Sources/Models/ServiceLog.swift"
    - "Sources/Models/TrackDay.swift"
    - "Sources/Models/TrackSession.swift"
    - "Sources/Models/VehicleSetup.swift"
    - "Sources/Models/TrackChecklist.swift"
  key_links:
    - "ServiceLog, TrackDay, VehicleSetup, and TrackChecklist declare optional vehicle: Vehicle? matching Vehicle cascade relationships"
    - "TrackSession declares trackDay: TrackDay? and ChecklistItem declares checklist: TrackChecklist?"
---

# Plan 1.4: Service Logbook & Track/Paddock SwiftData Models

<objective>
Implement the SwiftData `@Model` classes for 3-in-1 service logbook records and the complete Track & Paddock subsystem (`TrackDay`, `TrackSession`, `VehicleSetup`, `TrackChecklist`, `ChecklistItem`).

Purpose: Complete REQ-05 data modeling in parallel with Plan 1.3 so domain engines and persistence schema cover both daily road logbook and opt-in track/paddock data.
Output: `ServiceLog.swift`, `TrackDay.swift`, `TrackSession.swift`, `VehicleSetup.swift`, `TrackChecklist.swift`.
</objective>

<context>
Load these files for context:
- .gsd/REQUIREMENTS.md
- .gsd/phases/1/RESEARCH.md
- c:\Users\Francesco\Downloads\piano_d_azione_e_specifica_tecnica_overstint.md
</context>

<tasks>

<task type="auto">
  <name>Create Sources/Models/ServiceLog.swift and TrackDay/TrackSession models</name>
  <files>
    Sources/Models/ServiceLog.swift
    Sources/Models/TrackDay.swift
    Sources/Models/TrackSession.swift
  </files>
  <action>
    1. `Sources/Models/ServiceLog.swift`:
       - `@Model final class ServiceLog`:
         - `id: UUID`, `vehicle: Vehicle?`, `category: ServiceCategory`, `title: String`, `date: Date`, `counterAtService: Double`
         - `performedBy: PerformerType`, `workshopName: String?`
         - `partsCost: Double`, `laborCost: Double`, `totalCost: Double`
         - Ordinary: `resetComponentIDs: [UUID] = []`
         - Unexpected Repair: `symptomDescription: String?`, `downtimeDays: Int?`
         - Warranty: `warrantyType: WarrantyClaimType?`, `claimNumber: String?`, `coveredValueEstimate: Double?`
         - `notes: String?`
         - `@Relationship(deleteRule: .cascade, inverse: \MediaAttachment.serviceLog) var attachments: [MediaAttachment] = []`

    2. `Sources/Models/TrackDay.swift`:
       - `@Model final class TrackDay`:
         - `id: UUID`, `vehicle: Vehicle?`, `circuitName: String`, `date: Date`, `trackUsageAmount: Double`
         - `ambientTempC: Double?`, `trackTempC: Double?`, `weatherCondition: TrackWeather`
         - `appliedSetupID: UUID?`, `registrationCost: Double`, `logisticsCost: Double`
         - `multiplierApplied: Bool = false`, `notes: String?`
         - `@Relationship(deleteRule: .cascade, inverse: \TrackSession.trackDay) var sessions: [TrackSession] = []`

    3. `Sources/Models/TrackSession.swift`:
       - `@Model final class TrackSession`:
         - `id: UUID`, `trackDay: TrackDay?`, `sessionNumber: Int`, `recordedAt: Date`
         - `frontPressureHotBar: Double?`, `rearPressureHotBar: Double?`
         - `frontPressureReturnBar: Double?`, `rearPressureReturnBar: Double?`
         - `manualBestLapSeconds: Double?`, `countedAsHeatCycle: Bool`
         - `riderFeedback: String?`, `setupDeltaNotes: String?`
         - `@Relationship(deleteRule: .cascade, inverse: \MediaAttachment.trackSession) var attachments: [MediaAttachment] = []`

    AVOID: Adding `Sendable` to `@Model` classes or omitting `multiplierApplied` on `TrackDay`, because idempotent track wear multiplier application requires `multiplierApplied` and Swift 6 concurrency prohibits `Sendable` `@Model` classes.
  </action>
  <verify>
    powershell -NoProfile -Command "foreach ($pair in @(@('Sources/Models/ServiceLog.swift','resetComponentIDs'),@('Sources/Models/TrackDay.swift','multiplierApplied'),@('Sources/Models/TrackSession.swift','countedAsHeatCycle'))) { $c = Get-Content $pair[0] -Raw; if ($c -notmatch $pair[1]) { throw \"Missing $($pair[1]) in $($pair[0])\" } }; Write-Host 'Plan 1.4 Task 1 OK'"
  </verify>
  <done>
    `ServiceLog.swift`, `TrackDay.swift`, and `TrackSession.swift` implement all required fields, default values, and cascade relationships.
  </done>
</task>

<task type="auto">
  <name>Create VehicleSetup.swift and TrackChecklist.swift (including ChecklistItem)</name>
  <files>
    Sources/Models/VehicleSetup.swift
    Sources/Models/TrackChecklist.swift
  </files>
  <action>
    1. `Sources/Models/VehicleSetup.swift`:
       - `@Model final class VehicleSetup`:
         - `id: UUID`, `vehicle: Vehicle?`, `name: String`, `circuitName: String?`, `isRoadBaseline: Bool`
         - Suspension: `forkCompressionClicks: Int?`, `forkReboundClicks: Int?`, `forkPreloadTurns: Double?`, `forkHeightMm: Double?`, `shockCompressionClicks: Int?`, `shockReboundClicks: Int?`, `shockPreloadTurns: Double?`
         - Target Pressures (bar): `targetColdFrontBar: Double?`, `targetColdRearBar: Double?`, `targetHotFrontBar: Double?`, `targetHotRearBar: Double?`
         - Gearing & Electronics: `frontSprocketTeeth: Int?`, `rearSprocketTeeth: Int?`, `engineMap: String?`, `tractionControlLevel: String?`, `engineBrakeLevel: String?`, `antiWheelieLevel: String?`
         - `notes: String?`, `updatedAt: Date`

    2. `Sources/Models/TrackChecklist.swift`:
       - `@Model final class TrackChecklist`:
         - `id: UUID`, `vehicle: Vehicle?`, `title: String`, `phase: ChecklistPhase`
         - `@Relationship(deleteRule: .cascade, inverse: \ChecklistItem.checklist) var items: [ChecklistItem] = []`
       - `@Model final class ChecklistItem`:
         - `id: UUID`, `checklist: TrackChecklist?`, `title: String`, `torqueSpecNm: String?`, `isChecked: Bool`, `sortOrder: Int`

    AVOID: Storing target pressures in `psi` inside `VehicleSetup`; always store canonical `bar` in SwiftData models (matching `TrackSession` pressures in `bar`) so unit preference conversion (`bar`/`psi`) in `TrackEngine` and UI stays lossless.
  </action>
  <verify>
    powershell -NoProfile -Command "$s = Get-Content Sources/Models/VehicleSetup.swift -Raw; $c = Get-Content Sources/Models/TrackChecklist.swift -Raw; if ($s -notmatch 'isRoadBaseline' -or $s -notmatch 'targetHotFrontBar') { throw 'Invalid VehicleSetup' }; if ($c -notmatch 'final class TrackChecklist' -or $c -notmatch 'final class ChecklistItem' -or $c -notmatch 'torqueSpecNm') { throw 'Invalid TrackChecklist' }; Write-Host 'Plan 1.4 Task 2 OK'"
  </verify>
  <done>
    `VehicleSetup.swift` and `TrackChecklist.swift` (`TrackChecklist` + `ChecklistItem`) are implemented with full designated initializers and cascade relationships.
  </done>
</task>

</tasks>

<verification>
After all tasks, verify:
- [ ] All 5 SwiftData model files exist under `Sources/Models/` and match all fields in the specification.
</verification>

<success_criteria>
- [ ] All tasks verified
- [ ] Must-haves confirmed
</success_criteria>
