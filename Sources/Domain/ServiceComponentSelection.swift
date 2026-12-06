import Foundation

/// Component selection of the Add Service form when the category changes. Never turns a Checked choice into a reset.
enum ServiceComponentSelection: Sendable {
    struct Result: Sendable, Hashable {
        var selected: Set<UUID>
        var replaced: Set<UUID>
        /// Checked selections removed because the new category cannot hold checks.
        var deselectedChecked: Set<UUID>
    }

    static func afterCategoryChange(
        from old: ServiceCategory,
        to new: ServiceCategory,
        selected: Set<UUID>,
        replaced: Set<UUID>,
        pendingIDs: Set<UUID>
    ) -> Result {
        if old == new {
            return Result(selected: selected, replaced: replaced, deselectedChecked: [])
        }
        let oldChecks = ServiceLogEngine.offersCheckOnly(old)
        let newChecks = ServiceLogEngine.offersCheckOnly(new)
        if oldChecks && newChecks {
            return Result(selected: selected, replaced: replaced, deselectedChecked: [])
        }
        if oldChecks {
            return Result(
                selected: selected.intersection(replaced),
                replaced: [],
                deselectedChecked: selected.subtracting(replaced)
            )
        }
        if ServiceLogEngine.suggestsComponents(old) && !ServiceLogEngine.suggestsComponents(new) {
            return Result(selected: selected.intersection(pendingIDs), replaced: [], deselectedChecked: [])
        }
        return Result(selected: selected, replaced: [], deselectedChecked: [])
    }
}
