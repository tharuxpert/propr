import SwiftUI

/// The setup checklist's provider row: connecting one, so the first refine has a
/// model to use instead of failing with "No model selected".
///
/// Refine needs it; Lookup's Google source works without one, and Settings can add
/// one later, so onboarding can finish without it.
struct OnboardingProviderRow: View {
    @State private var modelStore = ModelStore.shared
    /// The sheet's subject: a new endpoint, or the connected one to edit.
    @State private var editor: Editor?
    @State private var keychainErrorMessage: String?

    private enum Editor: Identifiable {
        case add
        case edit(CustomEndpoint)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let endpoint): endpoint.id.uuidString
            }
        }
    }

    private var connected: (endpoint: CustomEndpoint, modelName: String)? {
        guard let model = modelStore.selectedModel(),
            let endpoint = modelStore.customEndpoints.first(where: { $0.id == model.endpointID })
        else { return nil }
        return (endpoint, model.displayName)
    }

    var body: some View {
        OnboardingChecklistRow(
            title: "AI provider",
            // Not marked optional: Refine, the main feature, needs it. It still does
            // not hold up the Start button, since Look Up works without one.
            detail: connected.map { "\($0.endpoint.name) · \($0.modelName)" }
                ?? "Needed for Refine. Any OpenAI-compatible service, with your own key."
        ) {
            OnboardingStatusIcon(isDone: connected != nil)
        } accessory: {
            if let connected {
                Button("Edit…") { editor = .edit(connected.endpoint) }
            } else {
                Button("Add…") { editor = .add }
            }
        }
        .sheet(item: $editor) { editor in
            switch editor {
            case .add:
                EndpointEditorSheet(
                    endpoint: nil,
                    existingEndpoints: modelStore.customEndpoints,
                    initialAPIKey: "",
                    onSave: add)
            case .edit(let endpoint):
                EndpointEditorSheet(
                    endpoint: endpoint,
                    existingEndpoints: modelStore.customEndpoints,
                    initialAPIKey: modelStore.apiKey(for: endpoint.id) ?? "",
                    onSave: update)
            }
        }
        .alert(
            "Could not save the API key",
            isPresented: Binding(
                get: { keychainErrorMessage != nil },
                set: { if !$0 { keychainErrorMessage = nil } })
        ) {
            Button("OK", role: .cancel) { keychainErrorMessage = nil }
        } message: {
            Text(keychainErrorMessage ?? "")
        }
    }

    private func add(_ endpoint: CustomEndpoint, apiKey: String) {
        save { try modelStore.addEndpoint(endpoint, apiKey: apiKey) }
    }

    private func update(_ endpoint: CustomEndpoint, apiKey: String) {
        save { try modelStore.updateEndpoint(endpoint, apiKey: apiKey) }
    }

    private func save(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            keychainErrorMessage = error.localizedDescription
        }
    }
}
