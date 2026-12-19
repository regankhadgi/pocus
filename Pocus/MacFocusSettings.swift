#if os(macOS)
import AppKit
import SwiftUI

struct MacFocusSettings: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var focus: MacFocus
    @State private var enabled: Bool
    @State private var start: String
    @State private var end: String
    @State private var names: [String] = []
    @State private var isLoading = false
    @State private var loadFailed = false

    init(focus: MacFocus) {
        self.focus = focus
        _enabled = State(initialValue: focus.shortcuts != nil)
        _start = State(initialValue: focus.shortcuts?.start ?? "")
        _end = State(initialValue: focus.shortcuts?.end ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mac Focus")
                .font(.system(.title, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Toggle("Control Mac Focus during Pocus sessions", isOn: $enabled)
            if enabled {
                shortcutPicker("When focus starts or resumes", selection: $start)
                shortcutPicker("When focus pauses or ends", selection: $end)
                if isLoading {
                    ProgressView("Loading shortcuts…")
                } else if loadFailed {
                    Text("Couldn’t load your shortcuts. Open Shortcuts and try refreshing.")
                        .foregroundStyle(.orange)
                } else if names.isEmpty {
                    Text("Create a start and an end shortcut in the Shortcuts app.")
                        .foregroundStyle(.secondary)
                }
                Text("Add a Set Focus action to each shortcut. Set the first to turn on your chosen Focus and the second to turn off that same Focus.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Open Shortcuts") {
                        NSWorkspace.shared.open(URL(filePath: "/System/Applications/Shortcuts.app"))
                    }
                    Button("Refresh list") { Task { await loadShortcuts() } }
                        .disabled(isLoading)
                }
            }
            if let problem = focus.problem {
                Text(problem).foregroundStyle(.orange)
                Button("Retry shortcut") { focus.retry() }
            }
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") {
                    focus.configure(enabled ? .init(start: start, end: end) : nil)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(enabled && (!names.contains(start) || !names.contains(end) || start == end || isLoading))
            }
        }
        .padding(24)
        .frame(width: 430)
        .task(id: enabled) { if enabled { await loadShortcuts() } }
    }

    private func shortcutPicker(_ title: String, selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            Text("Choose a shortcut").tag("")
            if !selection.wrappedValue.isEmpty && !names.contains(selection.wrappedValue) {
                Text("\(selection.wrappedValue) (unavailable)").tag(selection.wrappedValue)
            }
            ForEach(names, id: \.self) { name in
                Text(name).tag(name)
            }
        }
        .pickerStyle(.menu)
    }

    private func loadShortcuts() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            names = try await FocusShortcuts.list()
            loadFailed = false
        } catch {
            names = []
            loadFailed = true
        }
    }
}
#endif
