import SwiftUI

struct ComposerField: View {
    let placeholder: String
    @Binding var text: String
    let submit: () -> Void

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: QuickPromptStamp.composerFontSize))
            .lineLimit(1...5)
            .onKeyPress(.return, phases: .down) { key in
                guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView,
                      !editor.hasMarkedText() else { return .ignored }
                if key.modifiers.contains(.shift) {
                    editor.insertNewlineIgnoringFieldEditor(nil)
                } else {
                    submit()
                }
                return .handled
            }
            .onSubmit(submit)
    }
}

// The composer row: the mode key, the instruction field and its keys.
extension FloatingBarView {
    /// With text captured the bar can edit it or answer about it, so the fresh
    /// prompt stays open-ended. With an empty context the bar writes at the cursor
    /// instead, so the prompt asks for that.
    private var promptPlaceholder: String {
        // A stamp is landing where the placeholder would be.
        if quickPromptStamp != nil { return "" }
        if sessionState.isThreadMode {
            return sessionState.threadMessages.isEmpty ? "Ask anything…" : "Ask a follow-up…"
        }
        if sessionState.isAskMode {
            // The source strip above already shows the captured text, so the
            // prompt needn't point at it.
            return "Ask anything…"
        }
        if sessionState.hasAppliedResult {
            return "What should change next?"
        }

        return snapshot.contextText.isEmpty
            ? "What do you want to write?"
            : "Ask or edit anything…"
    }

    private var trimmedPrompt: String {
        prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var statusLabel: String? {
        if sessionState.isThinking { return "Thinking…" }
        if sessionState.isTyping { return "Typing…" }
        return nil
    }

    /// The instruction field with its key: ↩ to send, or a stop key while busy.
    /// The leading icon shows the mode and toggles it, like Tab: a question bubble
    /// for Ask, a turn arrow for a follow-up edit, a pencil for a first edit.
    var composerRow: some View {
        HStack(spacing: 10) {
            if !sessionState.isThreadMode {
                Button(action: toggleAskMode) {
                    Image(systemName: modeSymbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.tint)
                        .frame(width: 18)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .disabled(sessionState.isBusy)
                .help(
                    sessionState.isAskMode
                        ? "Ask: answers stay here and nothing in your text changes. Tab switches to Edit."
                        : "Edit: changes your text. Tab switches to Ask."
                )
            }

            ComposerField(placeholder: promptPlaceholder, text: $prompt, submit: submitPrompt)
                .focused($isPromptFocused)
                // Where a quick prompt's stamp lands.
                .onGeometryChange(for: CGPoint?.self) { proxy in
                    QuickPromptStamp.textOrigin(
                        of: proxy.frame(in: .named(QuickPromptStamp.stage)), inset: 0)
                } action: { origin in
                    if let origin { promptTextOrigin = origin }
                }
                .onKeyPress(.tab) {
                    guard !sessionState.isThreadMode else { return .ignored }
                    toggleAskMode()
                    return .handled
                }
                .onAppear {
                    // Auto-focus the input as soon as the bar appears
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        isPromptFocused = true
                    }
                }
                .onChange(of: sessionState.composerRevision) {
                    prompt = ""
                    DispatchQueue.main.async {
                        isPromptFocused = true
                    }
                }
                .disabled(sessionState.isBusy)

            if sessionState.isThreadMode {
                QuickAIComposerControls(
                    availableModels: modelStore.allAvailableModels,
                    selectedModelID: sessionState.selectedModelID ?? modelStore.selectedModelID,
                    isWebSearchEnabled: sessionState.isWebSearchEnabled,
                    hasWebSearchKey: KeychainManager.shared.tavilyAPIKey() != nil,
                    isBusy: sessionState.isBusy,
                    onSelectModel: { onSelectModel?($0) },
                    onToggleWebSearch: toggleWebSearch
                )
            } else {
                // Gone once typing starts, so it never crowds a real instruction.
                if prompt.isEmpty && quickPromptStamp == nil && !sessionState.isBusy {
                    ModeSwitchHint(
                        target: sessionState.isAskMode ? "Edit" : "Ask",
                        action: toggleAskMode
                    )
                    .transition(.opacity)
                }

                if let statusLabel {
                    Text(statusLabel)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }

                if sessionState.hasAppliedResult && !sessionState.isBusy, let onUndo {
                    Button(action: onUndo) {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(KeycapButtonStyle())
                    .help("Undo the last change")
                }
            }

            if sessionState.isBusy {
                Button(action: onStop) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.red)
                }
                .buttonStyle(KeycapButtonStyle())
                .help("Stop")
            } else {
                Button(action: submitPrompt) {
                    Image(systemName: "return")
                }
                .buttonStyle(KeycapButtonStyle(tint: trimmedPrompt.isEmpty ? nil : .accentColor))
                .disabled(trimmedPrompt.isEmpty)
                .help("Send")
            }
        }
        .animation(.easeOut(duration: 0.15), value: sessionState.isBusy)
    }

    private func toggleWebSearch() {
        guard KeychainManager.shared.tavilyAPIKey() != nil else {
            sessionState.showNotice("Add a Tavily API key in Settings → Quick AI to enable web search.")
            return
        }
        sessionState.isWebSearchEnabled.toggle()
        UserDefaults.standard.set(
            sessionState.isWebSearchEnabled, forKey: FloatingBarSessionState.webSearchPreferenceKey
        )
    }

    private func submitPrompt() {
        guard !trimmedPrompt.isEmpty else { return }
        send(trimmedPrompt, intent: sessionState.isAskMode ? .ask : .auto)
    }

    func send(_ instruction: String, intent: RefineIntent) {
        guard !sessionState.isBusy else { return }
        if intent == .ask {
            sessionState.startAskTurn(question: instruction)
            if sessionState.isThreadMode { prompt = "" }
        } else {
            sessionState.startRequest()
        }
        onRefine(instruction, intent)
    }

    private var modeSymbol: String {
        if sessionState.isAskMode { return "questionmark.bubble" }
        return sessionState.hasAppliedResult ? "arrow.turn.down.right" : "pencil.line"
    }

    private func toggleAskMode() {
        guard !sessionState.isBusy else { return }
        sessionState.isAskMode.toggle()
    }
}
