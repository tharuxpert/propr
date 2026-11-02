import SwiftUI

/// What onboarding's provider sheet is for: a new endpoint, or a connected one to edit.
enum ProviderEditor: Identifiable {
    case add
    case edit(CustomEndpoint)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let endpoint): endpoint.id.uuidString
        }
    }
}

extension View {
    /// Presents the endpoint editor for `editor` and saves through `ModelStore`, which
    /// also selects the new endpoint's first model when none is selected yet.
    func providerEditorSheet(_ editor: Binding<ProviderEditor?>) -> some View {
        modifier(ProviderEditorSheet(editor: editor))
    }
}

private struct ProviderEditorSheet: ViewModifier {
    @Binding var editor: ProviderEditor?
    @State private var keychainErrorMessage: String?

    private var modelStore: ModelStore { .shared }

    func body(content: Content) -> some View {
        content
            .sheet(item: $editor) { editor in
                switch editor {
                case .add:
                    EndpointEditorSheet(
                        endpoint: nil,
                        existingEndpoints: modelStore.customEndpoints,
                        initialAPIKey: "",
                        onSave: { endpoint, key in
                            save { try modelStore.addEndpoint(endpoint, apiKey: key) }
                        })
                case .edit(let endpoint):
                    EndpointEditorSheet(
                        endpoint: endpoint,
                        existingEndpoints: modelStore.customEndpoints,
                        initialAPIKey: modelStore.apiKey(for: endpoint.id) ?? "",
                        onSave: { endpoint, key in
                            save { try modelStore.updateEndpoint(endpoint, apiKey: key) }
                        })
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

    private func save(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            keychainErrorMessage = error.localizedDescription
        }
    }
}
