// A background task's details, opened by tapping it on the Running page
// (Dylan 2026-11-30: "a full page drawer modal … a checklist of things its
// done, how long it took, and when those tasks were finished"). Full
// height over a blurred background, a plain x at the top right. Read from
// the snapshot, so a running task's steps fill in as Jarvis works.
import SwiftUI
import JarvisKit

/// Which task the drawer shows.
struct TaskDetailID: Identifiable, Equatable {
    let id: String
    /// The row's name, shown if the task has left the snapshot.
    let name: String
}

struct TaskDetailSheet: View {
    @ObservedObject var today: TodayModel
    let id: String
    /// The row's own words, for a task that has just left the snapshot.
    let fallbackName: String
    @Environment(\.dismiss) private var dismiss

    private var running: RunningTask? { today.snapshot?.jobs?.running.first { $0.id == id } }
    private var finished: FinishedJob? { today.snapshot?.jobs?.finished?.first { $0.id == id } }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    tiles(now: context.date)
                    steps(now: context.date)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
        }
        .overlay(alignment: .topTrailing) {
            SheetCloseButton { dismiss() }.padding(.top, 6).padding(.trailing, 8)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
    }

    // MARK: Pieces

    /// The task's name, who's doing it, and how it stands.
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                JobChip(model: running?.model ?? finished?.model)
                Text(stateWord).font(.caption.weight(.semibold)).foregroundStyle(stateTint)
            }
            Text(running?.label ?? finished?.label ?? fallbackName)
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.frost)
                .padding(.trailing, 44)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 14)
    }

    /// Started, running for (or took), and finished.
    private func tiles(now: Date) -> some View {
        let start = (running?.startedAt ?? finished?.startedAt).flatMap(ISODate.parse)
        let end = finished?.finishedAt.flatMap(ISODate.parse)
        return HStack(spacing: 10) {
            tile("Started", start.map(Self.clock) ?? "–")
            if let start {
                tile(end == nil ? "Running for" : "Took", JobTimeline.duration((end ?? now).timeIntervalSince(start)))
            }
            tile("Finished", end.map(Self.clock) ?? (running?.isQueued == true ? "Queued" : "Not yet"))
        }
    }

    /// The checklist: each step done, with when it finished and how long
    /// it took, then the one still going.
    @ViewBuilder
    private func steps(now: Date) -> some View {
        let list = running?.steps ?? finished?.steps ?? []
        let rows = JobTimeline.rows(list, startedAt: running?.startedAt ?? finished?.startedAt)
        VStack(alignment: .leading, spacing: 0) {
            Text("Steps").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.frostDim).padding(.bottom, 8)
            if rows.isEmpty {
                // An older Jarvis: only the one line about where it's at.
                if let step = running?.step, !step.isEmpty {
                    stepRow(JobTimeline.Row(text: step, done: false, at: nil, took: nil), last: true)
                }
                Text("Jarvis will list each step here as he does it.")
                    .font(.footnote).foregroundStyle(Theme.frostFaint).padding(.top, 8)
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    stepRow(row, last: index == rows.count - 1)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.06)))
    }

    /// One step: a tick (or a spinner while it's going), its words, and
    /// when it finished with how long it took; a thin line joins them.
    private func stepRow(_ row: JobTimeline.Row, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                ZStack {
                    if row.done {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.moss)
                    } else if running != nil {
                        ProgressView().controlSize(.small).tint(OrbView.taskBlue(onLight: false))
                    } else {
                        Image(systemName: "circle").foregroundStyle(Theme.frostFaint)
                    }
                }
                .font(.system(size: 18))
                .frame(width: 22, height: 22)
                if !last {
                    Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1.5).frame(maxHeight: .infinity)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(row.text).font(.subheadline).foregroundStyle(row.done ? Theme.frost : Theme.frostDim)
                    .fixedSize(horizontal: false, vertical: true)
                if let at = row.at {
                    Text([Self.clock(at), row.took].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).monospacedDigit().foregroundStyle(Theme.frostFaint)
                }
            }
            .padding(.bottom, last ? 0 : 14)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44, alignment: .top)
        .accessibilityElement(children: .combine)
        .accessibilityValue(row.done ? "Done" : "In progress")
    }

    /// A small tile: a name over a number.
    private func tile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(Theme.frostDim)
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(Theme.frost)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
        .accessibilityElement(children: .combine)
    }

    // MARK: Words

    /// "Running", "Queued", or how it ended ("Live", "Failed"…).
    private var stateWord: String {
        if let running { return running.isQueued ? "Queued" : "Running" }
        return finished?.word ?? "Finished"
    }

    /// Blue while working, red when it failed, grey otherwise.
    private var stateTint: Color {
        if running != nil { return OrbView.taskBlue(onLight: false) }
        return finished?.state == "failed" ? Theme.rose : Theme.frostDim
    }

    /// "3:42 PM".
    static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
