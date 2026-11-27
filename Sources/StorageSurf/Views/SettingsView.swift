import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var path = ""

    var body: some View {
        @Bindable var model = model
        Form {
            Section("agy CLI") {
                LabeledContent("Detected") {
                    Text(model.agyURL?.path ?? "Not found").foregroundStyle(model.agyURL == nil ? .orange : .secondary)
                        .textSelection(.enabled)
                }
                TextField("Custom path (optional)", text: $path, prompt: Text("/opt/homebrew/bin/agy"))
                    .onSubmit(apply)
                HStack {
                    Button("Apply & Reconnect", action: apply)
                    if model.isLoadingModels { ProgressView().controlSize(.small) }
                }
            }
            Section("Model") {
                Picker("Default model", selection: $model.selectedModel) {
                    ForEach(model.models) { Text($0.displayName).tag($0.id) }
                }
                Text("\(model.models.count) models, fetched from `agy models` on every launch. New models show up automatically.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Refresh Models") { Task { await model.loadModels() } }
                if let e = model.modelsError { Text(e).font(.caption).foregroundStyle(.orange) }
            }
            Section("Assistant permissions") {
                Picker("Mode", selection: $model.mode) {
                    ForEach(AgentMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.radioGroup)
                Text(model.mode == .safe
                     ? "StorageSurf passes its own session settings to agy: only read-only commands (du, ls, mdfind, …) are allowed, and everything else is blocked. Your agy config file is not changed."
                     : "agy runs with your own settings.json (for example always-proceed), so the agent can run commands without asking.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .padding()
        .onAppear { path = model.agyPath }
    }

    private func apply() {
        model.agyPath = path
        Task { await model.setUpAgent() }
    }
}
