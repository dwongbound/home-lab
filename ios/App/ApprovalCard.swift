// The amber "Needs your OK" card, and the "That was wrong" sheet.
import SwiftUI
import JarvisKit

/// Jarvis asking before he does something. Approve/Deny until answered,
/// then how it ended (here, out loud, or timed out).
struct ApprovalCard: View {
    let approval: Approval
    let outcome: String?
    let onAnswer: (Bool) -> Void

    /// Label, what he wants to do, then the buttons or the outcome.
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Needs your OK")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.6)
                .foregroundStyle(Theme.ember)
            Text(ApprovalWording.toolLabel(approval.tool))
                .font(.headline)
            Text(ApprovalWording.readableSummary(approval.summary))
                .foregroundStyle(Theme.frost.opacity(0.8))
            if let outcome {
                Text(outcome)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(outcomeColor(outcome))
            } else {
                HStack(spacing: 10) {
                    Button { onAnswer(false) } label: {
                        Text("Deny").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(Theme.frost)
                    Button { onAnswer(true) } label: {
                        Text("Approve").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .tint(Theme.ember)
                    .foregroundStyle(Theme.basalt)
                }
                .font(.body.weight(.semibold))
            }
        }
        .padding(14)
        // No outline, no amber wash: the label and Approve carry the colour.
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Backing.style))
    }

    /// Green for a yes, amber for held, rose for everything else.
    private func outcomeColor(_ text: String) -> Color {
        if text.hasPrefix("Approved") { return Theme.moss }
        if text.hasPrefix("Holding") { return Theme.ember }
        return Theme.rose
    }
}

/// A settled approval in the conversation: one quiet line ("Approved:
/// Write notes.md", "Timed out: …"), only its icon coloured by how it
/// ended. A long one is cut at two lines; a tap opens it in full.
struct ApprovalLine: View {
    let text: String
    @State private var open = false

    /// A small icon and the line.
    var body: some View {
        Button { open.toggle() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(color)
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(Theme.frostDim)
                    .multilineTextAlignment(.leading)
                    .lineLimit(open ? nil : 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Touchable a little past the words, up to a 44 pt row.
            .contentShape(Rectangle().inset(by: -13))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// A tick, a cross, a clock or a pause.
    private var symbol: String {
        if text.hasPrefix("Approved") { return "checkmark.circle.fill" }
        if text.hasPrefix("Timed out") { return "clock.badge.xmark" }
        if text.hasPrefix("Holding") { return "pause.circle.fill" }
        return "xmark.circle.fill"
    }

    /// Green for a yes, amber for held, quiet for a timeout, rose for no.
    private var color: Color {
        if text.hasPrefix("Approved") { return Theme.moss }
        if text.hasPrefix("Holding") { return Theme.ember }
        if text.hasPrefix("Timed out") { return Theme.frostDim }
        return Theme.rose
    }
}

/// "That was wrong": what Dylan wanted instead. Jarvis turns these into a
/// fix and an eval case overnight.
struct WrongSheet: View {
    let item: ChatItem
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var sending = false

    /// The reply being flagged, a note box, Send and Close.
    var body: some View {
        NavigationStack {
            Form {
                Section("He said") {
                    Group {
                        Text(item.text).foregroundStyle(Theme.frostDim).lineLimit(6)
                    }
                    .fullWidthSeparators()
                }
                Section("What should he have said?") {
                    Group {
                        TextField("A few words is plenty", text: $note, axis: .vertical)
                            .lineLimit(3...8)
                    }
                    .fullWidthSeparators()
                }
            }
            .jarvisRows()
            .navigationTitle("That was wrong")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Send stays top right, where Apple puts it; the x takes the left.
                SheetClose(leading: true) { dismiss() }
                ToolbarItem(placement: .confirmationAction) {
                    if sending {
                        ProgressView().accessibilityLabel("Sending")
                    } else {
                        Button("Send") { send() }
                            .disabled(note.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Sends the flag and closes once the PC has it.
    private func send() {
        sending = true
        Task {
            let sent = await app.chat.flagWrong(item, note: note, app: app)
            sending = false
            if sent { dismiss() }
        }
    }
}
