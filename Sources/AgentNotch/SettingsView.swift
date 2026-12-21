import SwiftUI

/// Every setting in one place, in the Mac's own style.
struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section(tr("Agents")) {
                agent("claude", "Claude Code", model.claudeConfig)
                agent("codex", "Codex", model.codexConfig)
            }
            Section(tr("Alerts")) {
                Toggle(tr("When an agent finishes or asks something"), isOn: $model.agentAlertsEnabled)
                Toggle(tr("When a limit reaches 80% or 95%, or resets"), isOn: $model.limitAlertsEnabled)
                Toggle(tr("Play a sound"), isOn: $model.soundsEnabled)
            }
            Section(tr("Dictation")) {
                if !model.accessibilityReady {
                    permission(tr("Notice when you hold Space"), model.keyboardStatus, model.requestAccessibility)
                }
                if !model.voicePermissionsReady { permission(tr("Use the microphone"), tr("Your voice is turned into text on this Mac."), model.requestVoicePermissions) }
                Picker(tr("Language you speak"), selection: $model.selectedLocale) {
                    ForEach(AppModel.localeOptions, id: \.id) { Text($0.name).tag($0.id) }
                }
                TextField(tr("Names it should know"), text: $model.vocabulary, prompt: Text(tr("Separated by commas")))
                Toggle(tr("Remove hesitations such as “um”"), isOn: $model.removeFillers)
                Toggle(tr("Press Return after typing the text"), isOn: $model.autoEnter)
            }
            Section(tr("General")) {
                Picker(tr("Interface language"), selection: $model.uiLanguage) {
                    ForEach(UILanguage.allCases) { Text($0.nativeName).tag($0) }
                }
                Toggle(tr("Open at login"), isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
                Toggle(tr("Animations"), isOn: $model.effectsEnabled)
            }
            Section { LabeledContent(tr("Version"), value: AppVersion.current) }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 420)
    }

    @ViewBuilder
    private func agent(_ source: String, _ name: String, _ config: AgentConfiguration) -> some View {
        let connection = model.connection(source)
        LabeledContent {
            switch connection {
            case .on: Label(tr("Connected"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .notInstalled: Text(tr("Not installed")).foregroundStyle(.secondary)
            case .off, .partial: Button(tr("Connect")) { model.connect(source) }
            case .outdated: Button(tr("Update")) { model.connect(source) }
            }
        } label: {
            Text(name)
            Text(explanation(connection, source))
        }
        if let error = model.connectionErrors[source] { Text(error).font(.callout).foregroundStyle(.orange) }
        if connection != .notInstalled {
            Picker(tr("%@ model for new sessions", name), selection: Binding(get: { config.model }, set: { model.setDefaults(source, model: $0) })) {
                Text(tr("Default")).tag("")
                ForEach(config.models.filter { !$0.id.isEmpty }) { Text($0.name).tag($0.id) }
                if !config.model.isEmpty, !config.models.contains(where: { $0.id == config.model }) { Text(config.model).tag(config.model) }
            }
            let efforts = config.models.first { $0.id == config.model }?.efforts ?? []
            if !efforts.isEmpty {
                Picker(tr("%@ effort", name), selection: Binding(get: { config.effort }, set: { model.setDefaults(source, effort: $0) })) {
                    Text(tr("Default")).tag("")
                    ForEach(efforts, id: \.self) { Text(tr(AgentEffort.label($0))).tag($0) }
                    if !config.effort.isEmpty, !efforts.contains(config.effort) { Text(tr(AgentEffort.label(config.effort))).tag(config.effort) }
                }
            }
        }
    }

    private func explanation(_ connection: AppModel.Connection, _ source: String) -> String {
        switch connection {
        case .on: return source == "codex" ? tr("Shows when a turn ends, approvals and limits") : tr("Shows live activity, approvals and limits")
        case .partial: return tr("Partly connected. Connect again to finish.")
        case .outdated: return tr("Update to also notice turns that are stopped or fail")
        case .off: return tr("Adds AgentNotch to its settings. A backup is kept.")
        case .notInstalled: return tr("Install it, then come back here")
        }
    }

    private func permission(_ title: String, _ detail: String, _ action: @escaping () -> Void) -> some View {
        LabeledContent { Button(tr("Allow…"), action: action) } label: { Text(title); Text(detail) }
    }
}
