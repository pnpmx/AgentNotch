import SwiftUI
import UniformTypeIdentifiers

/// Where the camera is. Published apart from the model so that moving to
/// another display is the only thing that rebuilds the layout.
@MainActor
final class NotchGeometry: ObservableObject {
    @Published var cameraGap: CGFloat = 0
    @Published var barHeight: CGFloat = 32
    @Published var width: CGFloat = 0
    /// A row was opened or a preview unfolded: the window has to follow.
    var contentResized: (() -> Void)?
}

struct NotchView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var geometry: NotchGeometry

    var body: some View {
        VStack(spacing: 0) {
            CompactBar(model: model, geometry: geometry)
            if model.isExpanded {
                NotchPanelView(model: model)
                    .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 16)
                    .transition(.opacity)
            }
        }
        .frame(width: geometry.width, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in geometry.contentResized?() }
        .overlay {
            if model.dropTargeted {
                UnevenRoundedRectangle(bottomLeadingRadius: 18, bottomTrailingRadius: 18)
                    .strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $model.dropTargeted) { providers in
            loadURLs(providers) { model.pasteDroppedPaths($0) }
            return true
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private func loadURLs(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        let group = DispatchGroup()
        let collected = URLCollector()
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { collected.append(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { completion(collected.urls) }
        }
    }
}

/// Left of the camera: what your agents need. Right of it: what you have left.
struct CompactBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var geometry: NotchGeometry

    var body: some View {
        HStack(spacing: 0) {
            Button { model.togglePanel(.agents) } label: {
                Group {
                    if model.dropTargeted { label(Image(systemName: "arrow.down.doc.fill"), tr("Drop here"), tr("Pastes the path")) }
                    else if model.speechState != .idle { SpeechStatus(state: model.speechState, locale: model.localeName) }
                    else { StatusLabel(status: model.status, animated: model.effectsEnabled) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(tr("Agents"))
            .accessibilityValue([model.status.title, model.status.detail].joined(separator: ", "))
            Color.clear.frame(width: geometry.cameraGap)
            Button { model.togglePanel(.limits) } label: {
                VStack(spacing: 4) {
                    ForEach(model.limitSources, id: \.self) { source in
                        CompactUsage(name: source.agentName, source: source, snapshot: source == .codex ? model.codexUsage : model.claudeUsage)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(tr("Limits"))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .frame(height: geometry.barHeight)
    }

    private func label(_ icon: some View, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 7) { icon.font(.system(size: 13)); TwoLines(title: title, detail: detail) }
    }
}

private struct TwoLines: View {
    let title: String
    let detail: String
    var color = Color.white

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            if !detail.isEmpty { Text(detail).font(.system(size: 10)).foregroundStyle(Theme.secondary) }
        }
        .lineLimit(1).truncationMode(.tail)
    }
}

private struct StatusLabel: View {
    let status: NotchStatus
    let animated: Bool

    var body: some View {
        HStack(spacing: 7) {
            if status.kind == .working { Spinner(size: 14, turns: animated).frame(width: 14, height: 14) }
            else { StateMark(kind: status.kind, size: 14) }
            TwoLines(title: status.title, detail: status.detail, color: status.kind == .idle ? Theme.secondary : status.kind == .working ? .white : Theme.color(status.kind))
        }
        .help(status.detail.isEmpty ? status.title : status.title + " · " + status.detail)
    }
}

private struct SpeechStatus: View {
    let state: SpeechState
    let locale: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 7) {
            Group {
                switch state {
                case .preparing, .transcribing: Spinner(size: 14)
                case .failed: Image(systemName: "mic.slash.fill").foregroundStyle(Theme.failure)
                default:
                    Image(systemName: "mic.fill").foregroundStyle(Theme.failure)
                        .symbolEffect(.pulse, options: .repeat(.continuous), isActive: state == .listening && !reduceMotion)
                }
            }
            .font(.system(size: 13, weight: .semibold)).frame(width: 16, height: 16)
            TwoLines(title: state.shortLabel, detail: detail)
        }
    }

    private var detail: String {
        if case let .failed(message) = state { return message }
        return locale
    }
}

private struct CompactUsage: View {
    let name: String
    let source: UsageSource
    let snapshot: UsageSnapshot?

    var body: some View {
        let percent = snapshot?.primary?.percent()
        HStack(spacing: 5) {
            Text(name).font(.system(size: 10, weight: .medium)).frame(width: 36, alignment: .leading)
            UsageBar(percent: percent ?? 0, color: Theme.usage(percent ?? 0, source: source), height: 4)
            Text(percent.map(UsageFormatting.percent) ?? "–")
                .font(.system(size: 10, weight: .semibold).monospacedDigit()).frame(width: 29, alignment: .trailing)
        }
        .foregroundStyle(snapshot == nil ? Theme.tertiary : .white)
        .opacity(snapshot?.isStale() == true ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// Collects URLs from item-provider callbacks on arbitrary queues.
private final class URLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL] = []
    func append(_ url: URL) { lock.withLock { storage.append(url) } }
    var urls: [URL] { lock.withLock { storage } }
}
