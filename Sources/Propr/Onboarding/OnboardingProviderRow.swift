import SwiftUI

/// The setup checklist's provider row: connecting one, so the first refine has a
/// model to use instead of failing with "No model selected".
///
/// Refine needs it; Lookup's Google source works without one, and Settings can add
/// one later, so onboarding can finish without it.
struct OnboardingProviderRow: View {
    @State private var modelStore = ModelStore.shared
    @State private var editor: ProviderEditor?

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
        .providerEditorSheet($editor)
    }
}
