import MacCleanCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var restoreTarget: CleanRun?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .lastTextBaseline) {
                    SectionHeader(title: "History",
                                  subtitle: "Every cleanup is logged on this Mac. Nothing is sent anywhere.")
                    Button("Show Log File") { model.reveal(model.historyStore.fileURL.path) }
                        .disabled(!FileManager.default.fileExists(atPath: model.historyStore.fileURL.path))
                }
                if let msg = model.restoreMessage {
                    Card(tint: .green) {
                        HStack {
                            Text(msg)
                            Spacer()
                            Button { model.restoreMessage = nil } label: { Image(systemName: "xmark").accessibilityLabel("Dismiss") }.buttonStyle(.borderless)
                        }
                    }
                }
                if model.history.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "clock").font(.system(size: 40)).foregroundStyle(.secondary)
                        Text("No cleanups yet").font(.title3.weight(.semibold))
                        Text("After you clean, each run shows up here with what was removed.")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else {
                    let total = model.history.reduce(Int64(0)) { $0 + $1.bytesRemoved }
                    Text("\(Format.bytes(total)) cleaned in \(model.history.count) run\(model.history.count == 1 ? "" : "s")")
                        .font(.callout).foregroundStyle(.secondary)
                    ForEach(model.history) { run in
                        RunCard(run: run, restore: { restoreTarget = run })
                    }
                }
            }
            .padding(20)
        }
        .alert("Put these items back?", isPresented: Binding(get: { restoreTarget != nil }, set: { if !$0 { restoreTarget = nil } })) {
            Button("Cancel", role: .cancel) { restoreTarget = nil }
            Button("Put Back") {
                if let r = restoreTarget { model.restore(r) }
                restoreTarget = nil
            }
        } message: {
            Text("Items still in the Trash go back to where they were. Anything an app has already rebuilt is left as it is, and its old copy stays in the Trash.")
        }
    }
}

struct RunCard: View {
    @Environment(AppModel.self) private var model
    let run: CleanRun
    let restore: () -> Void
    @State private var expanded = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: run.method == .trash ? "trash" : "xmark.bin")
                        .foregroundStyle(run.method == .trash ? Color.accentColor : .red)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(run.date.formatted(date: .abbreviated, time: .shortened)).font(.headline)
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Format.bytes(run.bytesRemoved)).font(.headline).monospacedDigit()
                    if model.canRestore(run) {
                        Button("Put Back…", action: restore).controlSize(.small)
                    }
                    Button { withAnimation { expanded.toggle() } } label: {
                        Image(systemName: "chevron.right").rotationEffect(.degrees(expanded ? 90 : 0))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(expanded ? "Hide details" : "Show details")
                }
                if expanded {
                    Divider()
                    ForEach(run.items) { item in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.label)
                                Text(Format.tilde(item.path)).font(.caption).foregroundStyle(.tertiary)
                                if let s = item.skipped {
                                    Text("Skipped: \(s)").font(.caption).foregroundStyle(Color.warningText)
                                }
                                if !item.failures.isEmpty {
                                    Text("\(item.failures.count) file\(item.failures.count == 1 ? "" : "s") left in place (in use or blocked by macOS)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(item.skipped == nil ? Format.bytes(item.bytesRemoved) : "—")
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var subtitle: String {
        var s = run.method == .trash ? "Moved to Trash" : "Deleted permanently"
        let n = run.items.filter { $0.skipped == nil }.count
        s += " · \(n) item\(n == 1 ? "" : "s")"
        if run.restoredAt != nil { s += " · put back" }
        return s
    }
}
