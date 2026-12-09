import MacCleanCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var section: SidebarSection? = .cleanUp
    @State private var confirming = false

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                Section("Storage") {
                    ForEach(SidebarSection.available(in: .storage)) { SidebarRow(section: $0) }
                }
                Section("Clean") {
                    ForEach(SidebarSection.available(in: .clean)) { SidebarRow(section: $0) }
                }
                Section("Activity") {
                    ForEach(SidebarSection.available(in: .activity)) { SidebarRow(section: $0) }
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            Group {
                switch section ?? .cleanUp {
                case .storageMap: StorageMapView()
                case .appleData: AppleDataView()
                case .cleanUp: cleanUp
                case .applications: AppsView()
                case .largeFiles: LargeFilesView()
                case .duplicates: DuplicatesView()
                case .loginItems: LoginItemsView()
                case .history: HistoryView()
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .navigationTitle((section ?? .cleanUp).title)
        }
        .sheet(isPresented: Binding(get: { model.showWelcome }, set: { model.showWelcome = $0 })) {
            WelcomeView().environment(model)
        }
        .task {
            // Scanning only reads, so start right away.
            if model.scans.isEmpty && !model.isBusy { model.scan() }
        }
        .sheet(isPresented: $confirming) {
            ConfirmSheet(items: model.selectedScans) { items in
                confirming = false
                model.clean(items)
            } cancel: {
                confirming = false
            }
        }
    }

    private var cleanUp: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    DiskHeader()
                    if model.fullDiskAccess == .missing { AccessBanner() }
                    if let run = model.lastRun { ResultBanner(run: run) }
                    if model.scans.isEmpty {
                        EmptyStateView()
                    } else {
                        SafeItemsSection()
                        ReviewSection()
                    }
                }
                .padding(20)
            }
            if !model.scans.isEmpty {
                Divider()
                BottomBar(confirm: { confirming = true })
            }
        }
    }
}

// MARK: - Sidebar

/// The sidebar's sections. Later phases add cases (Storage Map, Applications...) and list them
/// in `available(in:)` once they ship, so the sidebar never shows an empty screen.
enum SidebarSection: String, Hashable, Identifiable, CaseIterable {
    case storageMap, appleData, cleanUp, applications, largeFiles, duplicates, loginItems, history

    enum Group { case storage, clean, activity }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .storageMap: return "Storage Map"
        case .appleData: return "Apple Data"
        case .cleanUp: return "Clean Up"
        case .applications: return "Applications"
        case .largeFiles: return "Large Files"
        case .duplicates: return "Duplicates"
        case .loginItems: return "Login Items"
        case .history: return "History"
        }
    }

    var symbol: String {
        switch self {
        case .storageMap: return "chart.pie"
        case .appleData: return "apple.logo"
        case .cleanUp: return "sparkles"
        case .applications: return "square.grid.2x2"
        case .largeFiles: return "doc.richtext"
        case .duplicates: return "doc.on.doc"
        case .loginItems: return "power"
        case .history: return "clock.arrow.circlepath"
        }
    }

    var group: Group {
        switch self {
        case .storageMap, .appleData: return .storage
        case .cleanUp, .applications, .largeFiles, .duplicates, .loginItems: return .clean
        case .history: return .activity
        }
    }

    static func available(in group: Group) -> [SidebarSection] {
        allCases.filter { $0.group == group }
    }
}

struct SidebarRow: View {
    let section: SidebarSection
    var body: some View {
        Label(section.title, systemImage: section.symbol).tag(section)
    }
}

// MARK: - Header

struct DiskHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Macintosh HD").font(.headline)
                        if let d = model.disk {
                            Text("\(Format.bytes(d.available)) free of \(Format.bytes(d.total))"
                                 + (d.purgeable >= 500_000_000 ? " · \(Format.bytes(d.purgeable)) more macOS can free by itself" : ""))
                                .font(.subheadline).foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    Spacer()
                    ScanButton()
                }
                if let d = model.disk {
                    DiskBar(disk: d, highlight: model.selectedBytes)
                    HStack(spacing: 16) {
                        Legend(color: .accentColor, text: "Used \(Format.bytes(d.used))")
                        if model.selectedBytes > 0 {
                            Legend(color: .green, text: "Selected \(Format.bytes(model.selectedBytes))")
                        }
                        Legend(color: Color.secondary.opacity(0.25), text: "Free \(Format.bytes(d.available))")
                        Spacer()
                        if let t = model.lastScan {
                            Text("Scanned \(t.formatted(date: .omitted, time: .shortened))")
                                .font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }
}

struct ScanButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button {
            model.scan()
        } label: {
            HStack(spacing: 6) {
                if model.phase == .scanning {
                    ProgressView().controlSize(.small)
                    Text("Scanning…")
                } else {
                    Image(systemName: "magnifyingglass")
                    Text(model.scans.isEmpty ? "Scan" : "Scan Again")
                }
            }
            .frame(minWidth: 100)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(model.isBusy)
    }
}

struct DiskBar: View {
    let disk: DiskSpace
    let highlight: Int64

    var body: some View {
        GeometryReader { geo in
            let total = max(Double(disk.total), 1)
            let usedW = geo.size.width * Double(disk.used) / total
            let hiW = min(usedW, geo.size.width * Double(highlight) / total)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18))
                Capsule().fill(Color.accentColor.gradient).frame(width: max(usedW, 6))
                if hiW > 0 {
                    // The part of "used" that the selected items would give back.
                    Rectangle().fill(Color.green.gradient)
                        .frame(width: max(hiW, 3))
                        .offset(x: usedW - max(hiW, 3))
                }
            }
            .clipShape(Capsule())
            .animation(.easeInOut(duration: 0.35), value: highlight)
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityLabel("Disk usage")
        .accessibilityValue("\(Format.bytes(disk.used)) used, \(Format.bytes(disk.available)) free")
    }
}

struct Legend: View {
    let color: Color
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

// MARK: - Banners

struct AccessBanner: View {
    @Environment(AppModel.self) private var model
    @State private var showWhy = false

    var body: some View {
        Card(tint: .orange) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.shield").font(.title2).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 6) {
                    Text("MacClean can't see everything yet").font(.headline)
                    Text("Without Full Disk Access, macOS hides some folders (like the Trash and some app caches), so sizes may be lower than they really are. Scanning and cleaning still work for everything MacClean can see.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Open System Settings") { model.openFullDiskAccessSettings() }
                        Button("How?") { showWhy.toggle() }
                            .popover(isPresented: $showWhy, arrowEdge: .bottom) { whyText }
                        Button("Check Again") { model.refreshAccess() }
                            .buttonStyle(.link)
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private var whyText: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Giving Full Disk Access").font(.headline)
            Text("1. Open System Settings → Privacy & Security → Full Disk Access.")
            Text("2. Turn on MacClean. If it isn't listed, click +, choose MacClean.app, then turn it on.")
            Text("3. Quit and reopen MacClean.")
            Divider()
            Text("MacClean only reads folder sizes with it. It still cleans only the caches on its fixed list, never your documents, and makes no network connections.")
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding()
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ResultBanner: View {
    @Environment(AppModel.self) private var model
    let run: CleanRun

    var body: some View {
        Card(tint: .green) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 4) {
                    if run.method == .trash {
                        Text("Moved \(Format.bytes(run.bytesRemoved)) to the Trash").font(.headline)
                        Text("The space comes back when you empty the Trash. Until then you can put everything back from History.")
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text("Freed \(Format.bytes(max(run.bytesRemoved, run.freeAfter - run.freeBefore)))").font(.headline)
                        Text("Deleted permanently.").font(.callout).foregroundStyle(.secondary)
                    }
                    let skipped = run.items.filter { $0.skipped != nil }
                    if !skipped.isEmpty {
                        Text("Skipped: " + skipped.map { "\($0.label) (\($0.skipped!))" }.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    let failed = run.items.reduce(0) { $0 + $1.failures.count }
                    if failed > 0 {
                        Text("\(failed) file\(failed == 1 ? "" : "s") were in use or blocked by macOS and stayed where they were.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Button { model.lastRun = nil } label: { Image(systemName: "xmark").accessibilityLabel("Dismiss") }
                        .buttonStyle(.borderless)
                        .help("Dismiss")
                    Spacer()
                    if run.method == .trash { Button("Open Trash") { model.openTrash() } }
                }
            }
        }
    }
}

struct EmptyStateView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "internaldrive").font(.system(size: 44)).foregroundStyle(.secondary)
            Text(model.phase == .scanning ? "Measuring caches…" : "See what's filling your disk")
                .font(.title3.weight(.semibold))
            Text("MacClean measures a fixed list of caches that apps and developer tools rebuild on their own. Nothing is changed until you choose items and confirm.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
    }
}

// MARK: - Bottom bar

struct BottomBar: View {
    @Environment(AppModel.self) private var model
    let confirm: () -> Void

    var body: some View {
        HStack {
            if case .cleaning(let label) = model.phase {
                ProgressView().controlSize(.small)
                Text("Cleaning \(label)…").foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(model.selectedScans.count) selected · \(Format.bytes(model.selectedBytes))")
                        .font(.headline).monospacedDigit()
                    Text(model.permanentDelete ? "Will be deleted permanently" : "Will be moved to the Trash")
                        .font(.caption)
                        .foregroundStyle(model.permanentDelete ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                }
            }
            Spacer()
            Button(model.permanentDelete ? "Delete Selected…" : "Clean Selected…", action: confirm)
                .buttonStyle(.borderedProminent)
                .tint(model.permanentDelete ? .red : .accentColor)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(model.selectedScans.isEmpty || model.isBusy)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

// MARK: - Card

struct Card<Content: View>: View {
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.map { AnyShapeStyle($0.opacity(0.10)) } ?? AnyShapeStyle(Color(nsColor: .controlBackgroundColor)))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder((tint ?? .primary).opacity(tint == nil ? 0.08 : 0.3))
            }
    }
}
