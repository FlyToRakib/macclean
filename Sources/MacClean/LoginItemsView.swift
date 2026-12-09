import MacCleanCore
import SwiftUI

/// Launch agents and daemons. Your own agents can be turned off (stopped, then moved to the
/// Trash); everything else links to System Settings.
struct LoginItemsView: View {
    @Environment(AppModel.self) private var model
    @State private var picked: Set<String> = []
    @State private var confirming = false
    @State private var result: CleanRun?

    private var yours: [LaunchJob] { model.loginJobs.filter { $0.scope == .user } }
    private var others: [LaunchJob] { model.loginJobs.filter { $0.scope != .user } }
    private var pickedJobs: [LaunchJob] { yours.filter { picked.contains($0.id) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                Text("Background helpers that macOS starts when you log in, when your Mac starts, or on a schedule. Apps you added yourself under Open at Login, and newer background items, are only shown in System Settings: macOS doesn't let other apps read that list.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let run = result { TrashResult(run: run) }
                if model.loginLoading && model.loginJobs.isEmpty {
                    HStack { ProgressView().controlSize(.small); Text("Reading launch agents…").foregroundStyle(.secondary) }
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                } else {
                    yoursSection
                    othersSection
                }
            }
            .padding(20)
        }
        .task { if model.loginJobs.isEmpty { model.scanLoginItems() } }
        .onChange(of: model.loginJobs) { _, new in picked = picked.filter { id in new.contains { $0.id == id } } }
        .alert("Turn off \(pickedJobs.count) item\(pickedJobs.count == 1 ? "" : "s")?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Turn Off") {
                let chosen = pickedJobs
                Task {
                    result = await model.turnOff(chosen)
                    picked = []
                }
            }
        } message: {
            Text(pickedJobs.map(\.displayName).joined(separator: ", ")
                 + ". MacClean stops each one now and moves its file to the Trash. The app it belongs to keeps working; it just won't start this helper by itself. Put it back from History and it starts again at your next login.")
        }
    }

    private var header: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Login Items").font(.headline)
                    Text(model.loginJobs.isEmpty ? "Launch agents and daemons"
                         : "\(yours.count) yours · \(others.count) for all users")
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Button {
                    model.scanLoginItems()
                } label: {
                    HStack(spacing: 6) {
                        if model.loginLoading { ProgressView().controlSize(.small) }
                        Text(model.loginLoading ? "Reading…" : "Look Again")
                    }
                    .frame(minWidth: 90)
                }
                .controlSize(.large)
                .disabled(model.loginLoading)
                Button("Login Items Settings") { model.openLoginItemsSettings() }
                    .controlSize(.large)
                    .help("System Settings → General → Login Items & Extensions")
            }
        }
    }

    @ViewBuilder private var yoursSection: some View {
        Text("Yours").font(.headline)
        Text("In ~/Library/LaunchAgents. MacClean can turn these off for you.")
            .font(.caption).foregroundStyle(.secondary)
        if yours.isEmpty {
            Text("None.").foregroundStyle(.secondary)
        } else {
            Card {
                VStack(spacing: 0) {
                    ForEach(Array(yours.enumerated()), id: \.element.id) { i, job in
                        LaunchJobRow(job: job, picked: Binding(
                            get: { picked.contains(job.id) },
                            set: { on in if on { picked.insert(job.id) } else { picked.remove(job.id) } }))
                        if i < yours.count - 1 { Divider() }
                    }
                }
            }
            HStack {
                Text("\(pickedJobs.count) selected").foregroundStyle(.secondary)
                Spacer()
                Button("Turn Off Selected…") { confirming = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(pickedJobs.isEmpty)
            }
        }
    }

    @ViewBuilder private var othersSection: some View {
        if !others.isEmpty {
            Text("For all users").font(.headline).padding(.top, 8)
            Text("In /Library. Changing these needs an administrator, so MacClean only shows them. Turn them off under “Allow in the Background” in System Settings, or with the app's own settings.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Card {
                VStack(spacing: 0) {
                    ForEach(Array(others.enumerated()), id: \.element.id) { i, job in
                        LaunchJobRow(job: job, picked: nil)
                        if i < others.count - 1 { Divider() }
                    }
                }
            }
        }
    }
}

struct LaunchJobRow: View {
    let job: LaunchJob
    let picked: Binding<Bool>?

    var body: some View {
        HStack(spacing: 10) {
            if let picked {
                Toggle("", isOn: picked).toggleStyle(.checkbox).labelsHidden()
                    .accessibilityLabel("Select \(job.displayName)")
            } else {
                Image(systemName: "lock").foregroundStyle(.tertiary).frame(width: 14)
                    .help("Needs an administrator")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(job.displayName).lineLimit(1)
                Text(job.program.map { Format.tilde($0) } ?? job.label)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            ForEach(badges, id: \.0) { Badge(text: $0.0, color: $0.1) }
            RevealButton(path: job.plistPath)
        }
        .padding(.vertical, 6)
        .help(Format.tilde(job.plistPath))
    }

    private var badges: [(String, Color)] {
        var b: [(String, Color)] = []
        if job.programMissing { b.append(("Program is gone", .orange)) }
        if job.loaded == true {
            if job.lastExitStatus == nil { b.append(("Running", .green)) }
            else if let s = job.lastExitStatus, s != 0 { b.append(("Fails to start", .orange)) }
        }
        if job.disabledInPlist { b.append(("Disabled", .secondary)) }
        else if job.keepAlive { b.append(("Always running", .blue)) }
        else if job.runAtLoad { b.append(("At login", .blue)) }
        else if job.scheduled { b.append(("Scheduled", .blue)) }
        return b
    }
}
