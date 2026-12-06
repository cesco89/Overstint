import Foundation
import Testing
@testable import Overstint

@Suite("ServiceComponentSelection")
struct ServiceComponentSelectionTests {
    private let pads = UUID()
    private let chain = UUID()
    private let oil = UUID()
    private let rear = UUID()

    @Test("Repair to ordinary deselects checked, keeps replaced")
    func repairToOrdinaryDeselectsChecked() {
        let result = ServiceComponentSelection.afterCategoryChange(
            from: .unexpectedRepair,
            to: .ordinary,
            selected: [pads, chain],
            replaced: [pads],
            pendingIDs: []
        )
        #expect(result.selected == [pads])
        #expect(result.deselectedChecked == [chain])
        #expect(result.replaced.isEmpty)
    }

    @Test("Repair to warranty keeps the choices")
    func repairToWarrantyKeepsChoices() {
        let result = ServiceComponentSelection.afterCategoryChange(
            from: .unexpectedRepair,
            to: .warranty,
            selected: [pads, chain],
            replaced: [pads],
            pendingIDs: []
        )
        #expect(result.selected == [pads, chain])
        #expect(result.replaced == [pads])
        #expect(result.deselectedChecked.isEmpty)
    }

    @Test("Ordinary to repair keeps only pending new components")
    func ordinaryToRepairKeepsPending() {
        let result = ServiceComponentSelection.afterCategoryChange(
            from: .ordinary,
            to: .unexpectedRepair,
            selected: [oil, rear],
            replaced: [],
            pendingIDs: [rear]
        )
        #expect(result.selected == [rear])
        #expect(result.replaced.isEmpty)
    }

    @Test("Ordinary to general maintenance changes nothing")
    func ordinaryToGeneralChangesNothing() {
        let result = ServiceComponentSelection.afterCategoryChange(
            from: .ordinary,
            to: .generalMaintenance,
            selected: [oil],
            replaced: [],
            pendingIDs: []
        )
        #expect(result.selected == [oil])
        #expect(result.deselectedChecked.isEmpty)
    }

    @Test("Only checked items to ordinary leaves nothing selected")
    func onlyCheckedToOrdinaryLeavesNothing() {
        let result = ServiceComponentSelection.afterCategoryChange(
            from: .unexpectedRepair,
            to: .ordinary,
            selected: [chain],
            replaced: [],
            pendingIDs: []
        )
        #expect(result.selected.isEmpty)
        #expect(result.deselectedChecked == [chain])
    }
}
