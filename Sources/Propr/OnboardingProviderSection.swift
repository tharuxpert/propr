import SwiftUI

/// Onboarding's second step: connecting a provider, so the first refine has a model
/// to use instead of failing with "No model selected".
///
/// Optional. Lookup's Google source works without one, and Settings can add one later.
struct OnboardingProviderSection: View {
    @State private var modelStore = ModelStore.shared
    @State private var isAddingEndpoint = false
    @State private var keychainErrorMessage: String?

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Propr sends your text to an OpenAI-compatible provider you choose, with your own API key.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                status
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        } label: {
            Label("AI Provider", systemImage: "cpu")
        }
        .sheet(isPresented: $isAddingEndpoint) {
            EndpointEditorSheet(
                endpoint: nil,
                existingEndpoints: modelStore.customEndpoints,
                initialAPIKey: "",
                onSave: add
            )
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

    private var status: some View {
        HStack(spacing: 8) {
            if let model = modelStore.selectedModel(),
                let endpoint = modelStore.customEndpoints.first(where: { $0.id == model.endpointID })
            {
                OnboardingStatusIcon(isDone: true)
                Text("\(endpoint.name) · \(model.displayName)")
                    .font(.callout)
                    .lineLimit(1)
                    .help("\(endpoint.name) · \(model.displayName)")
            } else {
                OnboardingStatusIcon(isDone: false)
                Text("Not set up yet")
                    .font(.callout)
            }

            Spacer(minLength: 8)

            Button(modelStore.customEndpoints.isEmpty ? "Add Provider…" : "Add Another…") {
                isAddingEndpoint = true
            }
        }
    }

    private func add(_ endpoint: CustomEndpoint, apiKey: String) {
        do {
            try modelStore.addEndpoint(endpoint, apiKey: apiKey)
        } catch {
            keychainErrorMessage = error.localizedDescription
        }
    }
}

/// A step's state: a green check once done, an empty circle until then. Neutral
/// rather than a warning, since nothing has gone wrong on a first run.
struct OnboardingStatusIcon: View {
    let isDone: Bool

    var body: some View {
        Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
    }
}
