import SwiftUI

/// Shareable weekly summary, rendered to a 1080×1350 PNG.
struct WrappedCard: View {
    let week: WeekSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                HStack(spacing: 40) {
                    Circle().stroke(Theme.codex, lineWidth: 3.5).frame(width: 14, height: 14)
                    Circle().stroke(Theme.claude, lineWidth: 3.5).frame(width: 14, height: 14)
                }
                .padding(.horizontal, 26).frame(height: 34)
                .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 15, bottomTrailingRadius: 15))
                Spacer()
            }
            Text(tr("My week with AI agents")).font(.system(size: 32, weight: .bold)).padding(.top, 50)
            Text("\(week.from) → \(week.to)").font(.system(size: 16)).foregroundStyle(.white.opacity(0.6)).padding(.top, 6)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 40) {
                stat("\(week.tasks)", tr("tasks finished"), .white)
                stat("+\(week.linesAdded.formatted())", tr("lines written"), Theme.codex)
                stat(String(format: "$%.2f", week.costUsd), tr("on Claude"), Theme.claude)
                stat(String(format: "%.1f", week.busyHours), tr("hours of agent work"), .white)
            }
            .padding(.top, 50)
            HStack(alignment: .bottom, spacing: 14) {
                let peak = max(1, week.dailyTasks.max() ?? 1)
                ForEach(Array(week.dailyTasks.enumerated()), id: \.offset) { _, n in
                    RoundedRectangle(cornerRadius: 6)
                        .fill(n == peak && n > 0 ? Theme.codex : Color.white.opacity(0.2))
                        .frame(width: 44, height: max(4, CGFloat(n) / CGFloat(peak) * 90))
                }
            }
            .frame(height: 96, alignment: .bottom)
            .padding(.top, 44)
            VStack(alignment: .leading, spacing: 10) {
                if let model = week.topModel { fact(tr("favourite model"), model) }
                if let project = week.topProject { fact(tr("top project"), project) }
                if let day = week.busiestDay { fact(tr("busiest day"), day.formatted(.dateTime.weekday(.wide))) }
            }
            .padding(.top, 30)
            Spacer()
            Text(tr("Made with AgentNotch · open source") + " · agentnotch.vercel.app")
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.45))
        }
        .padding(.horizontal, 45).padding(.bottom, 30)
        .frame(width: 540, height: 675)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red: 0.07, green: 0.08, blue: 0.11), Color(red: 0.11, green: 0.14, blue: 0.2),
                                            Color(red: 0.23, green: 0.15, blue: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func stat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 52, weight: .bold)).foregroundStyle(color).minimumScaleFactor(0.5).lineLimit(1)
            Text(label).font(.system(size: 15)).foregroundStyle(.white.opacity(0.6))
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.white.opacity(0.6)).frame(width: 160, alignment: .leading)
            Text(value).fontWeight(.semibold)
        }
        .font(.system(size: 15))
    }
}

/// The card at half size, with what can be done with it.
struct WeekSection: View {
    @ObservedObject var model: AppModel
    let week: WeekSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("Your week")).font(.system(size: 14, weight: .semibold))
                Spacer()
                IconButton(symbol: "xmark", label: tr("Close"), size: 11) { model.week = nil }
            }
            if week.tasks == 0 {
                Text(tr("No finished tasks in the last seven days. They are counted once an agent is connected."))
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                WrappedCard(week: week)
                    .scaleEffect(0.6, anchor: .topLeading)
                    .frame(width: 324, height: 405, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity)
                HStack(spacing: 8) {
                    if let url = model.weekImage {
                        Button(tr("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            .buttonStyle(ActionButton(compact: true))
                    }
                    Spacer()
                    Button(tr("Save image")) { save() }.buttonStyle(ActionButton(role: .primary, compact: true))
                }
            }
        }
    }

    private func save() {
        let renderer = ImageRenderer(content: WrappedCard(week: week).environment(\.colorScheme, .dark))
        renderer.scale = 2
        let directory = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let url = directory.appendingPathComponent("AgentNotch-\(AgentStats.key(Date())).png")
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]),
              (try? png.write(to: url, options: .atomic)) != nil else {
            model.notice = tr("Couldn't save the image.")
            return
        }
        model.weekImage = url
        model.notice = tr("Saved to your Desktop.")
    }
}
