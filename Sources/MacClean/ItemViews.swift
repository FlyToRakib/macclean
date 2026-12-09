import MacCleanCore
import SwiftUI

struct SectionHeader: View {
    let title: String
    let subtitle: String
    var trailing: String? = nil
    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if let trailing { Text(trailing).font(.callout.weight(.medium)).foregroundStyle(.secondary).monospacedDigit() }
        }
    }
}

struct SafeItemsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Safe to clean",
                          subtitle: "Caches that apps and tools rebuild by themselves.",
                          trailing: Format.bytes(model.cleanableBytes) + " available")
            Card {
                VStack(spacing: 0) {
                    let rows = model.visibleScans
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, scan in
                        SafeItemRow(scan: scan)
                        if i < rows.count - 1 { Divider().padding(.leading, 64) }
                    }
                    if rows.isEmpty {
                        Text("Nothing to clean right now.").foregroundStyle(.secondary).padding()
                    }
                }
            }
            if model.emptyCount > 0 {
                Text("\(model.emptyCount) other cache\(model.emptyCount == 1 ? " is" : "s are") empty or not on this Mac.")
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}

struct SafeItemRow: View {
    @Environment(AppModel.self) private var model
    let scan: ItemScan

    var body: some View {
        let selectable = scan.isCleanable && !model.isBusy
        HStack(alignment: .top, spacing: 12) {
            Toggle("", isOn: Binding(
                get: { model.selection.contains(scan.id) && scan.isCleanable },
                set: { _ in model.toggle(scan.id) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(!selectable)
                .padding(.top, 2)
                .accessibilityLabel("Select \(scan.item.label)")

            Image(systemName: scan.item.symbol)
                .font(.title3)
                .foregroundStyle(scan.isCleanable ? Color.accentColor : .secondary)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(scan.item.label).font(.body.weight(.medium))
                    if scan.inUse {
                        Badge(text: "In use", color: .orange)
                            .help("\(scan.item.owner?.displayName.capitalizedFirst ?? "Its app") is running. Quit it to clean this.")
                    }
                    if let r = scan.refusal {
                        Badge(text: "Protected", color: .red).help(r)
                    }
                }
                Text(scan.item.note).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if scan.inUse {
                    Text("Quit \(scan.item.owner?.displayName ?? "its app") to clean this.")
                        .font(.caption).foregroundStyle(Color.warningText)
                }
                Text(Format.tilde(scan.path)).font(.caption).foregroundStyle(.tertiary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.bytes(scan.size.bytes)).font(.body.weight(.semibold)).monospacedDigit()
                if !scan.size.complete {
                    Text("or more").font(.caption2).foregroundStyle(.tertiary)
                        .help("Some files couldn't be read without Full Disk Access.")
                }
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { if selectable { model.toggle(scan.id) } }
        .opacity(scan.isCleanable ? 1 : 0.7)
        .contextMenu {
            Button("Reveal in Finder") { model.reveal(scan.path) }
        }
    }
}

struct Badge: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.18)))
            .foregroundStyle(color)
    }
}

// MARK: - Review

struct ReviewSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Review yourself",
                          subtitle: "Large things MacClean will never delete. Look at them in Finder and decide.")
            if model.reviewLoading && model.review == nil {
                Card {
                    HStack { ProgressView().controlSize(.small); Text("Looking for large files and old folders…").foregroundStyle(.secondary) }
                }
            } else if let r = model.review {
                group("Big folders", r.folders)
                group("Biggest app data (~/Library/Application Support)", r.appData)
                group("Files over 1 GB outside ~/Library", r.largeFiles)
                group("node_modules not changed in 90+ days", r.oldNodeModules)
                if r.localSnapshots > 0 {
                    Label("\(r.localSnapshots) Time Machine local snapshot\(r.localSnapshots == 1 ? "" : "s"). macOS removes these by itself when space runs low.",
                          systemImage: "clock.arrow.circlepath")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if !r.trashReadable {
                    Label("The Trash's size is hidden until MacClean has Full Disk Access. You can check it in Finder.",
                          systemImage: "trash")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ items: [ReviewItem]) -> some View {
        if !items.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.bottom, 6)
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        ReviewRow(item: item)
                        if i < items.count - 1 { Divider() }
                    }
                }
            }
        }
    }
}

struct ReviewRow: View {
    @Environment(AppModel.self) private var model
    let item: ReviewItem

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1).truncationMode(.middle)
                Text(Format.tilde(item.path)).font(.caption).foregroundStyle(.tertiary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(item.note)
            }
            Spacer()
            Text(Format.bytes(item.bytes)).monospacedDigit().foregroundStyle(.secondary)
            Button("Reveal in Finder") { model.reveal(item.path) }
                .controlSize(.small)
        }
        .padding(.vertical, 7)
        .help(item.note)
    }

    private var symbol: String {
        switch item.kind {
        case .folder: return "folder"
        case .appData: return "app.badge"
        case .largeFile: return "doc"
        case .nodeModules: return "shippingbox"
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
