import MacCleanCore
import SwiftUI

/// Shared header for Large Files and Duplicates: both come from one walk of home.
struct FileScanHeader: View {
    @Environment(AppModel.self) private var model
    let title: String
    let subtitle: String

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if model.fileScanning || model.duplicatesLoading {
                    Button("Stop") { model.cancelFileScan() }
                } else {
                    Button(model.fileScan == nil ? "Scan Home Folder" : "Scan Again") { model.scanFiles() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
        }
    }
}

struct FileScanIntro: View {
    var body: some View {
        Text("MacClean reads your home folder once, without changing anything, and lists files of 1 MB or more. It skips ~/Library (app data), the Trash, hidden folders, project dependencies such as node_modules, and locked folders such as iCloud Drive. Nothing is ticked for you, and anything you move goes to the Trash, so you can put it back from History.")
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct FileScanningRow: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(model.fileScanning ? "Reading your home folder… \(model.fileScanCount.formatted()) files"
                 : "Comparing contents… \(Format.bytes(model.duplicateHashed)) read")
                .foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity).padding(.vertical, 30)
    }
}

// MARK: - Large files

struct LargeFilesView: View {
    @Environment(AppModel.self) private var model
    @State private var kind: FileKind?
    @State private var unusedOnly = false
    @State private var picked: Set<String> = []
    @State private var confirming = false
    @State private var result: CleanRun?

    static let unusedDays = 90
    static let maxRows = 500

    private var visible: [LargeFile] {
        model.largeFiles.filter { f in
            (kind == nil || f.file.kind == kind) && (!unusedOnly || f.isUnused(days: Self.unusedDays))
        }
    }
    private var pickedFiles: [LargeFile] { model.largeFiles.filter { picked.contains($0.id) } }
    private var pickedBytes: Int64 { pickedFiles.reduce(0) { $0 + $1.file.allocated } }

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                FileScanHeader(title: "Large Files", subtitle: subtitle)
                if model.fullDiskAccess == .missing { AccessBanner() }
                if let run = result { TrashResult(run: run) }
                if model.fileScan == nil && !model.fileScanning {
                    FileScanIntro()
                } else if model.fileScanning {
                    FileScanningRow()
                } else {
                    controls(threshold: $model.largeThreshold)
                    list
                }
            }
            .padding(20)
        }
        .onChange(of: model.largeFiles) { _, new in picked = picked.filter { id in new.contains { $0.id == id } } }
        .alert("Move \(pickedFiles.count) file\(pickedFiles.count == 1 ? "" : "s") to the Trash?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash") {
                let chosen = pickedFiles.map(\.target)
                Task {
                    result = await model.moveToTrash(chosen)
                    picked = []
                }
            }
        } message: {
            let names = pickedFiles.prefix(6).map(\.file.name).joined(separator: ", ")
            let more = pickedFiles.count > 6 ? " and \(pickedFiles.count - 6) more" : ""
            Text("\(names)\(more) (\(Format.bytes(pickedBytes))). These are your own files. You can put them back from History while they're still in the Trash; space is freed when you empty it.")
        }
    }

    private var subtitle: String {
        guard model.fileScan != nil else { return "Big files in your home folder" }
        let total = model.largeFiles.reduce(Int64(0)) { $0 + $1.file.allocated }
        return "\(model.largeFiles.count) files of \(Format.bytes(model.largeThreshold)) or more · \(Format.bytes(total))"
    }

    @ViewBuilder private func controls(threshold: Binding<Int64>) -> some View {
        HStack(spacing: 14) {
            Picker("At least", selection: threshold) {
                ForEach(LargeFiles.thresholds, id: \.self) { Text(Format.bytes($0)).tag($0) }
            }
            .frame(width: 170)
            Picker("Kind", selection: $kind) {
                Text("All kinds").tag(FileKind?.none)
                ForEach(FileKind.allCases.filter { k in model.largeFiles.contains { $0.file.kind == k } }, id: \.self) {
                    Label($0.title, systemImage: $0.symbol).tag(FileKind?.some($0))
                }
            }
            .frame(width: 210)
            Toggle("Not used in \(Self.unusedDays) days", isOn: $unusedOnly)
            Spacer()
        }
    }

    @ViewBuilder private var list: some View {
        let rows = visible
        if rows.isEmpty {
            Text(model.largeFiles.isEmpty ? "No files this big." : "No files match.")
                .foregroundStyle(.secondary).padding(.vertical, 20)
        } else {
            Card {
                VStack(spacing: 0) {
                    ForEach(Array(rows.prefix(Self.maxRows).enumerated()), id: \.element.id) { i, f in
                        LargeFileRow(file: f, picked: Binding(
                            get: { picked.contains(f.id) },
                            set: { on in if on { picked.insert(f.id) } else { picked.remove(f.id) } }))
                        if i < min(rows.count, Self.maxRows) - 1 { Divider().padding(.leading, 36) }
                    }
                }
            }
            if rows.count > Self.maxRows {
                Text("Showing the \(Self.maxRows) biggest of \(rows.count). Raise the size to narrow the list.")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            if model.fileScan?.complete == false {
                Text("Some folders couldn't be read, so a few files may be missing. Full Disk Access lets MacClean see them.")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            HStack {
                Text("\(pickedFiles.count) selected · \(Format.bytes(pickedBytes))").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("Move Selected to Trash…") { confirming = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(pickedFiles.isEmpty)
            }
        }
    }
}

struct LargeFileRow: View {
    let file: LargeFile
    @Binding var picked: Bool

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: $picked).toggleStyle(.checkbox).labelsHidden()
                .accessibilityLabel("Select \(file.file.name)")
            Image(systemName: file.file.kind.symbol).foregroundStyle(.secondary).frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.file.name).lineLimit(1).truncationMode(.middle)
                Text(Format.tilde((file.file.path as NSString).deletingLastPathComponent))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if file.isUnused(days: LargeFilesView.unusedDays) {
                Badge(text: "Unused \(file.lastActivity.formatted(.relative(presentation: .named)))", color: .orange)
            }
            Text(Format.bytes(file.file.allocated)).monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
            RevealButton(path: file.file.path)
        }
        .padding(.vertical, 6)
        .help(lastUsedHelp)
    }

    private var lastUsedHelp: String {
        var parts = ["Modified \(file.file.modified.formatted(date: .abbreviated, time: .omitted))"]
        if let d = file.lastOpened { parts.append("opened \(d.formatted(date: .abbreviated, time: .omitted))") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Duplicates

struct DuplicatesView: View {
    @Environment(AppModel.self) private var model
    @State private var picked: Set<String> = []
    @State private var confirming = false
    @State private var result: CleanRun?
    @State private var refusals: [String] = []

    static let maxGroups = 300

    private var pickedGroups: [DuplicateGroup] {
        model.duplicates.filter { g in g.copies.contains { picked.contains($0.id) } }
    }
    private var pickedCount: Int { model.duplicates.reduce(0) { $0 + $1.copies.filter { picked.contains($0.id) }.count } }
    private var pickedSavings: Int64 { model.duplicates.reduce(0) { $0 + $1.savings(removing: picked) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                FileScanHeader(title: "Duplicates", subtitle: subtitle)
                if model.fullDiskAccess == .missing { AccessBanner() }
                if let run = result { TrashResult(run: run) }
                ForEach(refusals, id: \.self) { Text($0).font(.caption).foregroundStyle(Color.warningText) }
                if model.fileScan == nil && !model.fileScanning {
                    FileScanIntro()
                    Text("Copies are matched by their full contents (SHA-256), not by name. You can never tick every copy of a file: one always stays.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if model.fileScanning || model.duplicatesLoading {
                    FileScanningRow()
                } else if model.duplicates.isEmpty {
                    Text("No duplicate files of 1 MB or more.").foregroundStyle(.secondary).padding(.vertical, 20)
                } else {
                    toolbar
                    ForEach(model.duplicates.prefix(Self.maxGroups)) { g in
                        DuplicateGroupCard(group: g, picked: $picked)
                    }
                    if model.duplicates.count > Self.maxGroups {
                        Text("Showing the \(Self.maxGroups) groups that free the most.").font(.caption).foregroundStyle(.tertiary)
                    }
                    footer
                }
            }
            .padding(20)
        }
        .onChange(of: model.duplicates) { _, new in
            picked = picked.filter { id in new.contains { $0.copies.contains { $0.id == id } } }
        }
        .alert("Move \(pickedCount) cop\(pickedCount == 1 ? "y" : "ies") to the Trash?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash") { moveSelected() }
        } message: {
            Text("At least one copy of each file stays where it is. Frees about \(Format.bytes(pickedSavings)) once you empty the Trash; until then you can put them back from History.")
        }
    }

    private var subtitle: String {
        guard model.fileScan != nil, !model.duplicatesLoading else { return "Identical files in your home folder" }
        let total = model.duplicates.reduce(Int64(0)) { $0 + $1.reclaimable }
        return "\(model.duplicates.count) files with copies · \(Format.bytes(total)) in extra copies"
    }

    private var toolbar: some View {
        HStack {
            Button("Select Extra Copies") {
                // Every copy but the suggested keeper: outside Downloads, oldest first.
                picked = Set(model.duplicates.flatMap { $0.suggestedRemovals.map(\.id) })
            }
            Button("Deselect All") { picked = [] }.disabled(picked.isEmpty)
            Spacer()
            Text("The copy marked Keep is outside Downloads and the oldest.").font(.caption).foregroundStyle(.tertiary)
        }
    }

    private var footer: some View {
        HStack {
            Text("\(pickedCount) selected · frees \(Format.bytes(pickedSavings))").monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Button("Move Selected to Trash…") { confirming = true }
                .buttonStyle(.borderedProminent)
                .disabled(pickedCount == 0)
        }
    }

    private func moveSelected() {
        var targets: [TrashTarget] = []
        var problems: [String] = []
        for g in pickedGroups {
            let remove = Set(g.copies.map(\.id)).intersection(picked)
            do { targets += try DuplicateFinder.targets(for: g, removing: remove) } catch {
                problems.append("\(g.suggestedKeeper.file.name): \(error)")
            }
        }
        refusals = problems
        guard !targets.isEmpty else { return }
        Task {
            result = await model.moveToTrash(targets)
            picked = []
        }
    }
}

struct DuplicateGroupCard: View {
    let group: DuplicateGroup
    @Binding var picked: Set<String>

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: group.suggestedKeeper.file.kind.symbol).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(group.suggestedKeeper.file.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text("\(group.copies.count) copies · \(Format.bytes(group.size)) each")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                ForEach(group.copies) { c in
                    copyRow(c)
                }
            }
        }
    }

    @ViewBuilder private func copyRow(_ c: DuplicateCopy) -> some View {
        let on = picked.contains(c.id)
        // The last unticked copy can't be ticked: one always stays.
        let othersAllPicked = group.copies.allSatisfy { $0.id == c.id || picked.contains($0.id) }
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { on },
                set: { v in if v { picked.insert(c.id) } else { picked.remove(c.id) } }))
                .toggleStyle(.checkbox).labelsHidden()
                .disabled(!on && othersAllPicked)
                .accessibilityLabel("Select \(Format.tilde(c.file.path))")
                .help(!on && othersAllPicked ? "One copy always stays" : "")
            VStack(alignment: .leading, spacing: 1) {
                Text(Format.tilde(c.file.path)).lineLimit(1).truncationMode(.middle)
                Text("Modified \(c.file.modified.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if c.id == group.suggestedKeeper.id { Badge(text: "Keep", color: .green) }
            if c.privateBytes < group.size / 10 {
                Badge(text: "Shares space", color: .secondary)
                    .help("An APFS clone: it shares its space with another copy, so moving it frees little.")
            }
            RevealButton(path: c.file.path)
        }
        .padding(.leading, 4)
    }
}
