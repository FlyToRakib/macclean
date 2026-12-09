import MacCleanCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmPermanent = false
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { model.permanentDelete },
                    set: { on in
                        if on { confirmPermanent = true } else { model.permanentDelete = false }
                    })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Delete permanently instead of moving to the Trash")
                        Text("Frees space right away, but cleanups can't be undone. Off by default.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("Cleaning") }

            Section {
                Toggle("Open MacClean at login", isOn: Binding(
                    get: { openAtLogin },
                    set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                        }
                        openAtLogin = SMAppService.mainApp.status == .enabled
                    }))
                if SMAppService.mainApp.status == .requiresApproval {
                    Text("Allow MacClean in System Settings → General → Login Items & Extensions.")
                        .font(.caption).foregroundStyle(Color.warningText)
                }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(Color.warningText) }
                Toggle("Show free space in the menu bar", isOn: Binding(
                    get: { model.showMenuBar }, set: { model.showMenuBar = $0 }))
            } header: { Text("Startup and menu bar") } footer: {
                Text("With the menu bar item on, closing the window keeps MacClean running there.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Alert me when free space is low", isOn: Binding(
                    get: { model.lowSpaceAlert }, set: { model.lowSpaceAlert = $0 }))
                Picker("Below", selection: Binding(get: { model.lowSpaceThreshold }, set: { model.lowSpaceThreshold = $0 })) {
                    ForEach(LowSpaceMonitor.thresholds, id: \.self) { Text(Format.bytes($0)).tag($0) }
                }
                .disabled(!model.lowSpaceAlert)
                Toggle("Clean caches automatically", isOn: Binding(
                    get: { model.autoClean }, set: { model.autoClean = $0 }))
                Picker("How often", selection: Binding(get: { model.autoCleanInterval }, set: { model.autoCleanInterval = $0 })) {
                    ForEach(AutoClean.Interval.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .disabled(!model.autoClean)
                if let last = model.lastAutoClean, model.autoClean {
                    Text("Last ran \(last.formatted(date: .abbreviated, time: .shortened)).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: { Text("While MacClean is open") } footer: {
                Text("Both are off by default and only run while MacClean is open (in the window or the menu bar). The alert checks free space every 5 minutes and never scans. The automatic clean moves only logs, npm, Yarn and Cargo download caches, Xcode DerivedData and Simulator caches to the Trash, skips anything in use, and tells you what it moved. Put it back from History.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                ForEach(model.defaultPersonal, id: \.self) { p in
                    Label(Format.tilde(p), systemImage: "person.crop.square").foregroundStyle(.secondary)
                }
            } header: {
                Text("Personal folders")
            } footer: {
                Text("The cache cleaner never touches these. In Large Files and Duplicates you can move a file you tick from inside them to the Trash, after a confirmation, and put it back from History.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                ForEach(model.defaultLocked, id: \.self) { p in
                    Label(Format.tilde(p), systemImage: "lock.fill").foregroundStyle(.secondary)
                }
                ForEach(model.userProtected, id: \.self) { p in
                    HStack {
                        Label(Format.tilde(p), systemImage: "lock")
                        Spacer()
                        Button { model.userProtected.removeAll { $0 == p } } label: { Image(systemName: "minus.circle").accessibilityLabel("Stop protecting \(Format.tilde(p))") }
                            .buttonStyle(.borderless)
                            .help("Stop protecting this folder")
                    }
                }
                Button("Protect a Folder…") { model.addProtectedFolder() }
            } header: {
                Text("Locked folders")
            } footer: {
                Text("MacClean never touches these folders, anything inside them, or any folder that contains one. Add your projects folder here.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    switch model.fullDiskAccess {
                    case .granted: Label("Granted", systemImage: "checkmark.shield.fill").foregroundStyle(.green)
                    case .missing: Label("Not granted", systemImage: "exclamationmark.shield").foregroundStyle(Color.warningText)
                    case .unknown: Label("Unknown", systemImage: "questionmark.circle").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open System Settings") { model.openFullDiskAccessSettings() }
                }
            } header: { Text("Full Disk Access") } footer: {
                Text("Used only to measure folders macOS hides by default. MacClean makes no network connections and collects no data.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 820)
        .alert("Delete permanently?", isPresented: $confirmPermanent) {
            Button("Cancel", role: .cancel) {}
            Button("Turn On", role: .destructive) { model.permanentDelete = true }
        } message: {
            Text("Cleaned items will be deleted right away instead of going to the Trash. You won't be able to put them back. You'll still confirm each cleanup.")
        }
        .onAppear { model.refreshAccess() }
    }
}
