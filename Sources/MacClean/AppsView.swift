import AppKit
import MacCleanCore
import SwiftUI

/// Installed apps with their size and data, an uninstaller that only moves things to the
/// Trash, and leftovers of apps that are gone. Nothing is moved without a confirmation.
struct AppsView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: Tab = .installed
    @State private var sort: Sort = .size
    @State private var search = ""
    @State private var selected: InstalledApp?
    @State private var unusedOnly = false

    enum Tab: Hashable { case installed, leftovers }
    enum Sort: String, CaseIterable, Identifiable {
        case size = "Size", name = "Name", lastUsed = "Last opened"
        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if model.fullDiskAccess == .missing { AccessBanner() }
                Picker("Show", selection: $tab) {
                    Text("Installed (\(model.apps.count))").tag(Tab.installed)
                    Text("Leftovers (\(model.leftovers.count))").tag(Tab.leftovers)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 360)
                switch tab {
                case .installed: installed
                case .leftovers: LeftoversView()
                }
            }
            .padding(20)
        }
        .task { if !model.appsScanned { model.scanApps() } }
        .sheet(item: $selected) { app in
            AppDetailSheet(app: app) { selected = nil }
        }
    }

    private var header: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Applications").font(.headline)
                    let total = model.apps.reduce(Int64(0)) { $0 + $1.bytes }
                    Text(model.apps.isEmpty ? "Apps in /Applications and ~/Applications"
                         : "\(model.apps.count) apps · \(Format.bytes(total))")
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Button {
                    model.scanApps()
                } label: {
                    HStack(spacing: 6) {
                        if model.appsLoading { ProgressView().controlSize(.small) }
                        Text(model.appsLoading ? "Looking…" : "Look Again")
                    }
                    .frame(minWidth: 100)
                }
                .controlSize(.large)
                .disabled(model.appsLoading)
            }
        }
    }

    private var visibleApps: [InstalledApp] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        var list = q.isEmpty ? model.apps : model.apps.filter {
            $0.name.lowercased().contains(q) || ($0.bundleID?.lowercased().contains(q) ?? false)
        }
        if unusedOnly { list = list.filter { LastUsedText.isStale($0.lastUsed) } }
        switch sort {
        case .size: return list.sorted { $0.bytes > $1.bytes }
        case .name: return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .lastUsed:
            // Longest unused first; apps Spotlight has no date for go last.
            return list.sorted { ($0.lastUsed ?? .distantFuture) < ($1.lastUsed ?? .distantFuture) }
        }
    }

    @ViewBuilder private var installed: some View {
        HStack {
            TextField("Search apps", text: $search)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
            Toggle("Not opened in 90 days", isOn: $unusedOnly)
                .help("Apps Spotlight saw last opened more than 90 days ago. Apps it has no date for are hidden.")
            Spacer()
            Picker("Sort by", selection: $sort) {
                ForEach(Sort.allCases) { Text($0.rawValue).tag($0) }
            }
            .frame(width: 200)
        }
        if model.appsLoading && model.apps.isEmpty {
            HStack { ProgressView().controlSize(.small); Text("Measuring apps…").foregroundStyle(.secondary) }
                .frame(maxWidth: .infinity).padding(.vertical, 40)
        } else {
            let rows = visibleApps
            Card {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, app in
                        AppRow(app: app, refusal: model.appRefusals[app.path]) { selected = app }
                        if i < rows.count - 1 { Divider().padding(.leading, 48) }
                    }
                    if rows.isEmpty { Text("No apps match.").foregroundStyle(.secondary).padding() }
                }
            }
            Text("Click an app to see its data and remove it. Apps made by Apple, apps that are open, and apps that need an administrator or their own uninstaller are listed but can't be removed here.")
                .font(.caption).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Rows

struct AppIcon: View {
    let path: String
    var size: CGFloat = 32
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

enum LastUsedText {
    static func text(_ d: Date?) -> String {
        guard let d else { return "Last opened: unknown" }
        if Calendar.current.isDateInToday(d) { return "Opened today" }
        return "Last opened \(d.formatted(.relative(presentation: .named)))"
    }

    /// Not opened for 90 days or more.
    static func isStale(_ d: Date?) -> Bool {
        guard let d else { return false }
        return Date().timeIntervalSince(d) > 90 * 86_400
    }
}

struct AppRow: View {
    let app: InstalledApp
    let refusal: AppRemoval.Refusal?
    let open: () -> Void

    var body: some View {
        Button(action: open) { content }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows its data and whether it can be removed")
    }

    private var content: some View {
        HStack(spacing: 12) {
            AppIcon(path: app.path)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(app.name).font(.body.weight(.medium)).lineLimit(1)
                    if app.isAppStore { Badge(text: "App Store", color: .secondary) }
                    if refusal != nil {
                        Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                            .help(refusal.map { "\($0)" } ?? "")
                            .accessibilityLabel("Can't be removed here")
                    }
                }
                Text(LastUsedText.text(app.lastUsed) + (app.version.map { $0.isEmpty ? "" : " · version \($0)" } ?? ""))
                    .font(.caption)
                    .foregroundStyle(LastUsedText.isStale(app.lastUsed) ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
            }
            Spacer()
            Text(Format.bytes(app.bytes)).monospacedDigit().foregroundStyle(.secondary)
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
    }
}

// MARK: - Detail and uninstall

struct AppDetailSheet: View {
    @Environment(AppModel.self) private var model
    let app: InstalledApp
    let done: () -> Void

    @State private var data: [AppDataItem]?
    @State private var picked: Set<String> = []
    /// Fingerprints taken when the data was listed, so anything changed meanwhile is refused.
    @State private var targets: [String: TrashTarget] = [:]
    @State private var confirming = false
    @State private var working = false
    @State private var result: CleanRun?

    private var refusal: AppRemoval.Refusal? { model.appRefusals[app.path] }
    private var pickedBytes: Int64 {
        app.bytes + (data ?? []).filter { picked.contains($0.path) }.reduce(0) { $0 + $1.bytes }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AppIcon(path: app.path, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.title3.weight(.semibold))
                    Text(Format.tilde(app.path)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Text(details).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if result == nil { Button("Reveal in Finder") { model.reveal(app.path) } }
            }

            if let run = result {
                TrashResult(run: run)
            } else {
                if let r = refusal {
                    Card(tint: .orange) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "lock.fill").foregroundStyle(.orange)
                            Text("\(r)").fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                dataList
            }

            Divider()
            HStack {
                if result == nil && refusal == nil {
                    Text("\(picked.count + 1) item\(picked.isEmpty ? "" : "s") · \(Format.bytes(pickedBytes)) will go to the Trash")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if result != nil {
                    Button("Done", action: done).keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                    Button("Move to Trash…") { confirming = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(refusal != nil || data == nil || working)
                }
            }
        }
        .padding(20)
        .frame(width: 600)
        .frame(minHeight: 360)
        .task { await load() }
        .alert("Move \(app.name) to the Trash?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash") { Task { await remove() } }
        } message: {
            Text("\(app.name) and \(picked.count) data item\(picked.count == 1 ? "" : "s") (\(Format.bytes(pickedBytes))) go to the Trash. You can put them back from History while they're still in the Trash. Space is freed when you empty the Trash.")
        }
    }

    private var details: String {
        var parts: [String] = []
        if let v = app.version, !v.isEmpty { parts.append("Version \(v)") }
        parts.append(app.isAppStore ? "From the App Store" : (app.teamID.map { "Signed by team \($0)" } ?? "Not signed by a developer"))
        parts.append("App \(Format.bytes(app.bytes))")
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var dataList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Data it keeps in your Library").font(.headline)
            if let data {
                if data.isEmpty {
                    Text("No data found.").foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(data) { item in
                                DataRow(item: item, picked: Binding(
                                    get: { picked.contains(item.path) },
                                    set: { on in if on { picked.insert(item.path) } else { picked.remove(item.path) } }),
                                        enabled: refusal == nil)
                                Divider()
                            }
                        }
                    }
                    .frame(maxHeight: 240)
                    if refusal == nil {
                        Text("Ticked: named exactly after this app. Unticked: named after the app's name or its developer, so probably its data, but check before you tick.")
                            .font(.caption).foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                HStack { ProgressView().controlSize(.small); Text("Looking for its data…").foregroundStyle(.secondary) }
            }
        }
    }

    private func load() async {
        let items = await model.footprint(for: app)
        var t: [String: TrashTarget] = [:]
        t[app.path] = TrashTarget.scanned(app.path, label: app.name, source: .app, owner: app.owner)
        for i in items {
            t[i.path] = TrashTarget.scanned(i.path, label: "\(app.name): \(i.kind)", source: .app, owner: app.owner)
        }
        targets = t
        data = items
        picked = Set(items.filter(\.preselected).map(\.path))
    }

    private func remove() async {
        working = true
        let chosen = ([app.path] + (data ?? []).map(\.path).filter { picked.contains($0) }).compactMap { targets[$0] }
        result = await model.moveToTrash(chosen)
        working = false
    }
}

struct DataRow: View {
    @Environment(AppModel.self) private var model
    let item: AppDataItem
    @Binding var picked: Bool
    let enabled: Bool

    var body: some View {
        HStack(spacing: 10) {
            // A refused app shows its data for information only, with nothing ticked.
            if enabled {
                Toggle("", isOn: $picked).toggleStyle(.checkbox).labelsHidden()
                    .accessibilityLabel("Include \(item.kind)")
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.kind)
                Text(Format.tilde(item.path)).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(Format.bytes(item.bytes)).monospacedDigit().foregroundStyle(.secondary)
            RevealButton(path: item.path)
        }
        .padding(.vertical, 5)
    }
}

/// What happened after a move to the Trash.
struct TrashResult: View {
    @Environment(AppModel.self) private var model
    let run: CleanRun

    var body: some View {
        let moved = run.items.filter { !$0.entries.isEmpty }
        let skipped = run.items.filter { $0.skipped != nil }
        let failed = run.items.filter { !$0.failures.isEmpty }
        Card(tint: failed.isEmpty && skipped.isEmpty ? .green : .orange) {
            VStack(alignment: .leading, spacing: 6) {
                Text(moved.isEmpty ? "Nothing was moved" : "Moved \(moved.count) item\(moved.count == 1 ? "" : "s") (\(Format.bytes(run.bytesRemoved))) to the Trash")
                    .font(.headline)
                if !moved.isEmpty {
                    Text("Put them back from History while they're still in the Trash. Space is freed when you empty the Trash.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(skipped) { i in
                    Text("Skipped \(Format.tilde(i.path)): \(i.skipped ?? "")").font(.caption).foregroundStyle(.secondary)
                }
                if !failed.isEmpty {
                    Text("macOS didn't allow \(failed.count) item\(failed.count == 1 ? "" : "s") to move. If it's an app, drag it to the Trash in Finder, or allow MacClean in System Settings → Privacy & Security → App Management.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !moved.isEmpty {
                    Button("Open Trash") { model.openTrash() }
                }
            }
        }
    }
}

// MARK: - Leftovers

struct LeftoversView: View {
    @Environment(AppModel.self) private var model
    @State private var picked: Set<String> = []
    @State private var confirming = false
    @State private var result: CleanRun?
    @State private var targets: [String: TrashTarget] = [:]

    private var pickedGroups: [LeftoverGroup] { model.leftovers.filter { picked.contains($0.id) } }
    private var pickedBytes: Int64 { pickedGroups.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Data named after apps that aren't installed any more. MacClean can't be sure these are unused (an app may live somewhere else, or be reinstalled later), so nothing is ticked. Check each one before you move it.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let run = result { TrashResult(run: run) }
            if model.leftovers.isEmpty {
                Text(model.appsLoading ? "Looking…" : "No leftovers found.").foregroundStyle(.secondary).padding(.vertical, 20)
            } else {
                Card {
                    VStack(spacing: 0) {
                        ForEach(Array(model.leftovers.enumerated()), id: \.element.id) { i, g in
                            LeftoverRow(group: g, picked: Binding(
                                get: { picked.contains(g.id) },
                                set: { on in if on { picked.insert(g.id) } else { picked.remove(g.id) } }))
                            if i < model.leftovers.count - 1 { Divider() }
                        }
                    }
                }
                HStack {
                    Text("\(pickedGroups.count) selected · \(Format.bytes(pickedBytes))").monospacedDigit().foregroundStyle(.secondary)
                    Spacer()
                    Button("Move Selected to Trash…") { confirming = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(pickedGroups.isEmpty)
                }
            }
        }
        .onChange(of: model.leftovers) { _, new in
            // Fingerprint everything as it was listed.
            var t: [String: TrashTarget] = [:]
            for g in new {
                for i in g.items {
                    t[i.path] = TrashTarget.scanned(i.path, label: "\(g.bundleID): \(i.kind)", source: .leftover)
                }
            }
            targets = t
            picked = picked.filter { id in new.contains { $0.id == id } }
        }
        .onAppear {
            if targets.isEmpty {
                for g in model.leftovers {
                    for i in g.items { targets[i.path] = TrashTarget.scanned(i.path, label: "\(g.bundleID): \(i.kind)", source: .leftover) }
                }
            }
        }
        .alert("Move \(pickedGroups.count) leftover\(pickedGroups.count == 1 ? "" : "s") to the Trash?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash") {
                let chosen = pickedGroups.flatMap(\.items).compactMap { targets[$0.path] }
                Task {
                    result = await model.moveToTrash(chosen)
                    picked = []
                }
            }
        } message: {
            Text(pickedGroups.map(\.bundleID).joined(separator: ", ") + " (\(Format.bytes(pickedBytes))). You can put them back from History while they're still in the Trash.")
        }
    }
}

struct LeftoverRow: View {
    let group: LeftoverGroup
    @Binding var picked: Bool
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Toggle("", isOn: $picked).toggleStyle(.checkbox).labelsHidden()
                    .accessibilityLabel("Select \(group.bundleID)")
                VStack(alignment: .leading, spacing: 1) {
                    Text(group.bundleID).lineLimit(1)
                    Text(Set(group.items.map(\.kind)).sorted().joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(Format.bytes(group.bytes)).monospacedDigit().foregroundStyle(.secondary)
                Button { withAnimation { expanded.toggle() } } label: {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(expanded ? 90 : 0))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(expanded ? "Hide files" : "Show files")
            }
            if expanded {
                ForEach(group.items) { i in
                    HStack {
                        Text(Format.tilde(i.path)).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(Format.bytes(i.bytes)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        RevealButton(path: i.path)
                    }
                    .padding(.leading, 28)
                }
            }
        }
        .padding(.vertical, 7)
    }
}
