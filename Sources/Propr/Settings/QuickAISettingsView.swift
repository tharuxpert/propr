import SwiftUI

/// The Quick AI pane: web search configuration and local chat history.
struct QuickAISettingsView: View {
    private let chatStore = QuickAIChatStore.shared

    @AppStorage(FloatingBarSessionState.webSearchPreferenceKey) private var webSearchDefault = true
    @State private var tavilyKey = ""
    @State private var hasSavedKey = false
    @State private var statusMessage: String?
    @State private var showingClearConfirmation = false

    private var trimmedTavilyKey: String {
        tavilyKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var savedChatsSummary: String {
        switch chatStore.sessions.count {
        case 0: return "No saved chats"
        case 1: return "1 saved chat"
        case let count: return "\(count) saved chats"
        }
    }

    var body: some View {
        SettingsPane {
            SettingsForm {
                SettingsRow("Web Search") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            SecureField("Tavily API Key", text: $tavilyKey, prompt: Text("tvly-…"))
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { saveTavilyKey() }
                            Button("Save") { saveTavilyKey() }
                                .disabled(trimmedTavilyKey.isEmpty)
                            if hasSavedKey {
                                Button("Clear") { clearTavilyKey() }
                            }
                        }

                        if let statusMessage {
                            Text(statusMessage)
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else if hasSavedKey {
                            Label {
                                Text("Saved in Keychain")
                            } icon: {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        }

                        Toggle("Enable web search by default", isOn: $webSearchDefault)
                            .disabled(!hasSavedKey)

                        SettingsNote(
                            "Uses Tavily when the model needs live web results. Your key is stored securely in macOS Keychain."
                        )
                    }
                }

                SettingsRow("Chat History") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Text(savedChatsSummary)
                                .foregroundStyle(.secondary)
                            Button("Clear All Chats…") {
                                showingClearConfirmation = true
                            }
                            .disabled(chatStore.sessions.isEmpty)
                        }

                        SettingsNote(
                            "Only conversations started with ⌃⌃ are saved locally. Threads auto-morphed from ⌘⌘ are never stored."
                        )
                    }
                }
            }
        }
        .onAppear {
            loadTavilyKey()
        }
        .confirmationDialog(
            "Clear all saved chats?",
            isPresented: $showingClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear All Chats", role: .destructive) {
                chatStore.clearAllSessions()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes all saved Quick AI conversations.")
        }
    }

    private func loadTavilyKey() {
        if let saved = KeychainManager.shared.tavilyAPIKey(), !saved.isEmpty {
            tavilyKey = saved
            hasSavedKey = true
        } else {
            tavilyKey = ""
            hasSavedKey = false
        }
        statusMessage = nil
    }

    private func saveTavilyKey() {
        let trimmed = trimmedTavilyKey
        guard !trimmed.isEmpty else { return }
        do {
            try KeychainManager.shared.saveTavilyAPIKey(trimmed)
            tavilyKey = trimmed
            hasSavedKey = true
            statusMessage = nil
        } catch {
            statusMessage = "Could not save key: \(error.localizedDescription)"
        }
    }

    private func clearTavilyKey() {
        KeychainManager.shared.deleteTavilyAPIKey()
        tavilyKey = ""
        hasSavedKey = false
        statusMessage = nil
    }
}

#Preview {
    QuickAISettingsView()
        .frame(width: 780, height: 560)
}
