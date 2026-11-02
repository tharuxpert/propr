import Foundation
import Testing

@testable import Propr

/// A model stays selected while any exist, so removing the selected one does not
/// switch Refine off with others still configured.
struct ModelSelectionRepairTests {
    private func model(_ name: String) -> ModelSelection {
        ModelSelection(
            id: UUID(), displayName: name, endpointID: UUID(), modelName: name,
            baseURL: "https://api.example.com/v1")
    }

    @Test("A selection whose model still exists is kept")
    func keepsExisting() {
        let first = model("first"), second = model("second")
        #expect(ModelStore.repairedSelection(current: second.id, available: [first, second]) == second.id)
    }

    @Test("A removed or missing selection falls back to the first model")
    func fallsBackToFirst() {
        let first = model("first"), second = model("second")
        #expect(ModelStore.repairedSelection(current: UUID(), available: [first, second]) == first.id)
        #expect(ModelStore.repairedSelection(current: nil, available: [first, second]) == first.id)
    }

    @Test("With no models left there is nothing to select")
    func emptyWhenNoModels() {
        #expect(ModelStore.repairedSelection(current: UUID(), available: []) == nil)
    }
}
