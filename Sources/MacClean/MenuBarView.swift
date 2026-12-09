import MacCleanCore
import SwiftUI

/// The menu bar item's label: free space at a glance.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let d = model.disk {
            let free = LowSpaceMonitor.available(d)
            let low = model.lowSpaceAlert && free < model.lowSpaceThreshold
            Label(Format.bytes(free), systemImage: low ? "externaldrive.badge.exclamationmark" : "internaldrive")
                .labelStyle(.titleAndIcon)
                .accessibilityLabel("MacClean: \(Format.bytes(free)) available")
        } else {
            Image(systemName: "internaldrive").accessibilityLabel("MacClean")
        }
    }
}

/// The menu bar window: free space, a cache scan, and the way into the app. It never cleans.
struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("MacClean").font(.headline)
                Spacer()
                Button { model.backgroundCheck() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Check free space again")
                    .accessibilityLabel("Check free space again")
            }
            if let d = model.disk {
                diskSummary(d)
            }
            Divider()
            scanSection
            Divider()
            HStack {
                Button("Open MacClean") { open() }
                    .keyboardShortcut(.defaultAction)
                Spacer()
                Button("Settings…") {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { model.refreshDisk() }
    }

    private func diskSummary(_ d: DiskSpace) -> some View {
        let free = LowSpaceMonitor.available(d)
        let usedFraction = d.total > 0 ? Double(d.total - free) / Double(d.total) : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(Format.bytes(free)).font(.title2.weight(.semibold)).monospacedDigit()
                Text("available of \(Format.bytes(d.total))").foregroundStyle(.secondary)
            }
            ProgressView(value: min(max(usedFraction, 0), 1))
                .tint(usedFraction > 0.9 ? .orange : .accentColor)
                .accessibilityLabel("Disk used")
                .accessibilityValue("\(Int(usedFraction * 100)) percent")
            if d.purgeable > 0 {
                Text("Includes \(Format.bytes(d.purgeable)) macOS can free by itself.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var scanSection: some View {
        if model.phase == .scanning {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Looking for caches…").foregroundStyle(.secondary) }
        } else if model.lastScan != nil {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Format.bytes(model.cleanableBytes)) of caches to clean")
                        .fixedSize(horizontal: false, vertical: true)
                    if let d = model.lastScan {
                        Text("Checked \(d.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Review…") { open() }
            }
        } else {
            HStack {
                Text("Find caches you can clean").foregroundStyle(.secondary)
                Spacer()
                Button("Scan") { model.scan() }
            }
        }
        if let last = model.lastAutoClean, model.autoClean {
            Text("Automatic clean: last ran \(last.formatted(.relative(presentation: .named)))")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func open() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
