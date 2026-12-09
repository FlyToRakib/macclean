import MacCleanCore
import SwiftUI

/// Shown on first launch, and from Help → Welcome to MacClean.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch page {
            case 0: what
            case 1: access
            default: undo
            }
            Spacer(minLength: 0)
            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<3) { i in
                        Circle().fill(i == page ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 7, height: 7)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Page \(page + 1) of 3")
                Spacer()
                if page > 0 { Button("Back") { page -= 1 } }
                Button(page == 2 ? "Get Started" : "Continue") {
                    if page < 2 { page += 1 } else { finish() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(28)
        .frame(width: 540, height: 420)
    }

    private var what: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "sparkles").font(.largeTitle).foregroundStyle(.tint).accessibilityHidden(true)
            Text("Welcome to MacClean").font(.title.weight(.semibold))
            Text("See what uses your disk and free space safely.").foregroundStyle(.secondary)
            bullet("checkmark.circle", "It cleans a fixed list of caches that apps rebuild by themselves.")
            bullet("checkmark.circle", "It shows big files, duplicates, apps and login items, and moves only what you tick.")
            bullet("xmark.circle", "It never touches iCloud Drive, Keychains, .ssh or folders you lock.")
            bullet("xmark.circle", "It needs no administrator password, makes no network connections and collects no data.")
        }
    }

    private var access: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(.tint).accessibilityHidden(true)
            Text("See everything with Full Disk Access").font(.title2.weight(.semibold))
            Text("macOS hides some folders (the Trash, Mail, Messages, some app caches) until you allow it. Without it MacClean still works, but some sizes are lower than they really are.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("1. Click Open System Settings below.")
                Text("2. Turn on MacClean in the list (add it with + if it's missing).")
                Text("3. Come back here. MacClean notices on its own.")
            }
            Text("If macOS asks whether MacClean may access data from other apps, choose Allow: it's needed to measure app data, and MacClean only reads it.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Open System Settings") { model.openFullDiskAccessSettings() }
                switch model.fullDiskAccess {
                case .granted: Label("Granted", systemImage: "checkmark.shield.fill").foregroundStyle(.green)
                case .missing: Label("Not yet", systemImage: "exclamationmark.shield").foregroundStyle(Color.warningText)
                case .unknown: EmptyView()
                }
            }
        }
        .onAppear { model.refreshAccess() }
    }

    private var undo: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "arrow.uturn.backward.circle").font(.largeTitle).foregroundStyle(.tint).accessibilityHidden(true)
            Text("Everything can be undone").font(.title2.weight(.semibold))
            bullet("trash", "Things go to the Trash, not straight away. Space is freed when you empty it.")
            bullet("clock.arrow.circlepath", "History lists every cleanup. Put Back returns items while they're still in the Trash.")
            bullet("menubar.rectangle", "MacClean sits in the menu bar with your free space. Turn that off, or set a low-space alert, in Settings.")
        }
    }

    private func bullet(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: "welcomed")
        model.showWelcome = false
        dismiss()
    }
}
