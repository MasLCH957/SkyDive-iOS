import SwiftUI
import UIKit

/// Pick or edit the OpenAI-compatible endpoint that sees the screen.
/// The model must accept image input and tool calls, or it cannot drive
/// the phone. Keys live in the Keychain, one slot per provider.
struct ProviderPage: View {
    @Binding var setup: RouterSetup
    @State private var draft = RouterSetup.saved.provider
    @State private var note: String?
    @State private var good = false
    @State private var testing = false

    var body: some View {
        ChoicePage(title: "API provider") {
            FlightSection(title: "Saved", footer: "The model must support image input and tool calls.", inset: 18) {
                ForEach(setup.providers) { provider in
                    Button { pick(provider) } label: {
                        FlightRow(title: "\(provider.name)",
                                  note: "\(provider.model.isEmpty ? provider.baseURL : provider.model)",
                                  icon: "server.rack", hue: .sky) {
                            if provider.id == setup.provider.id {
                                Image(systemName: "checkmark").font(.body.weight(.semibold))
                                    .foregroundStyle(FlightPalette.sea)
                            }
                        }
                    }
                    .buttonStyle(RowButton()).accessibilityIdentifier("ai.provider.\(provider.id)")
                }
            }
            FlightSection(title: "Add a preset", inset: 18) {
                ForEach(APIProvider.presets.filter { preset in !setup.providers.contains { $0.id == preset.id } }) { preset in
                    Button { pick(preset) } label: {
                        FlightRow(title: "\(preset.name)", note: "\(preset.baseURL)", icon: "plus.circle.fill", hue: .mint)
                    }
                    .buttonStyle(RowButton())
                }
                Button { pick(.custom()) } label: {
                    FlightRow(title: "Custom", note: "Any OpenAI-compatible base URL", icon: "plus.circle.fill", hue: .lilac)
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("ai.provider.custom")
            }
            FlightSection(title: "Endpoint", footer: "Base URL may end in /v1 or not. Model is the exact name your provider uses.", inset: 18) {
                field("Name", text: $draft.name)
                field("Base URL", text: $draft.baseURL)
                field("Model", text: $draft.model)
            }
            FlightSection(footer: "Copy your API key first, then paste it here. It is stored in this phone’s Keychain.", inset: 18) {
                Button { paste() } label: {
                    FlightRow(title: "Paste API key",
                              note: RouterVault.saved(draft) ? "A key is saved for \(draft.name)" : "No key saved yet",
                              icon: "key.fill", hue: .rose)
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("ai.provider.key")
                Button { test() } label: {
                    FlightRow(title: testing ? "Testing…" : "Test connection",
                              note: "Checks the key against \(draft.name)", icon: "antenna.radiowaves.left.and.right", hue: .sky)
                }
                .buttonStyle(RowButton()).disabled(testing).accessibilityIdentifier("ai.provider.test")
                if setup.providers.count > 1, setup.providers.contains(where: { $0.id == draft.id }) {
                    Button(role: .destructive) { remove() } label: {
                        FlightRow(title: "Remove \(draft.name)", icon: "trash.fill", hue: .rose)
                    }
                    .buttonStyle(RowButton())
                }
            }
            if let note {
                Text(note).font(.subheadline.weight(.medium))
                    .foregroundStyle(good ? FlightPalette.sea : FlightPalette.ink)
                    .padding(.horizontal, 16).accessibilityIdentifier("ai.provider.note")
            }
            Button("Save & use \(draft.name)") { save() }
                .buttonStyle(FlightButton()).disabled(!draft.ready)
                .accessibilityIdentifier("ai.provider.save")
        }
    }
    private func field(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.body.weight(.medium)).frame(width: 86, alignment: .leading)
            TextField(title, text: text)
                .font(.body.monospaced()).autocorrectionDisabled()
                .textInputAutocapitalization(.never).keyboardType(.URL)
        }
        .padding(.horizontal, 18).padding(.vertical, 13)
    }
    private func pick(_ provider: APIProvider) {
        draft = provider
        note = nil
    }
    private func save() {
        var next = setup
        next.provider = draft
        setup = next
        note = "\(draft.name) is now in use."
        good = true
    }
    private func paste() {
        guard let key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty, !key.contains(where: { $0.isWhitespace }) else {
            note = "Copy your API key first, then tap Paste."
            good = false
            return
        }
        save()
        do {
            try RouterVault.write(key, for: draft)
            note = "Key saved for \(draft.name)."
            good = true
        } catch {
            note = (error as? GlideError)?.message ?? "Couldn’t save the key."
            good = false
        }
    }
    private func test() {
        guard draft.ready else {
            note = "Fill in the base URL and model first."
            good = false
            return
        }
        guard let key = RouterVault.read(draft) else {
            note = "Paste a key for \(draft.name) first."
            good = false
            return
        }
        testing = true
        note = nil
        let target = draft
        Task {
            do {
                let ok = try await RouterCatalog.accepts(key, provider: target)
                note = ok ? "\(target.name) accepted the key." : "\(target.name) didn’t accept that key."
                good = ok
            } catch {
                note = "Couldn’t reach \(target.name). Check the base URL and your connection."
                good = false
            }
            testing = false
        }
    }
    private func remove() {
        try? RouterVault.clear(draft)
        var next = setup
        next.providers.removeAll { $0.id == draft.id }
        if next.provider.id == draft.id, let first = next.providers.first { next.provider = first }
        setup = next
        draft = next.provider
        note = "Removed."
        good = true
    }
}
