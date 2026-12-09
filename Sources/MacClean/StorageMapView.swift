import MacCleanCore
import SwiftUI

/// Read-only map of what fills the disk: categories, a treemap you can drill into, and a list.
/// Nothing on this screen changes anything; the only actions are Reveal in Finder and opening
/// System Settings → Storage.
struct StorageMapView: View {
    @Environment(AppModel.self) private var model
    /// Paths opened so far; empty means the top level ("Macintosh HD").
    @State private var trail: [String] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StorageHeader()
                if model.fullDiskAccess == .missing { AccessBanner() }
                if let map = model.storageMap {
                    let root = topLevel(map)
                    let current = node(for: trail.last, in: map, root: root)
                    Breadcrumb(trail: trail, root: root, map: map) { trail = Array(trail.prefix($0)) }
                    TreemapView(node: current) { open($0) }
                    StorageList(node: current, open: { open($0) })
                    Text("Sizes are space used on disk. Files that APFS shares between copies (clones) are counted for each copy, so totals can be a little higher than what deleting would free.")
                        .font(.caption).foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !model.storageScanning {
                    StorageEmptyState()
                }
            }
            .padding(20)
        }
        .onChange(of: model.storageMap?.date) { _, _ in
            // Keep the place in the map if it still exists after a rescan.
            if let map = model.storageMap {
                trail = trail.filter { map.node(at: $0)?.canOpen == true }
            }
        }
    }

    private func open(_ n: StorageNode) {
        guard n.canOpen else { return }
        trail.append(n.path)
    }

    /// The node for a path, or the top level when nil or no longer in the map.
    private func node(for path: String?, in map: StorageMap, root: StorageNode) -> StorageNode {
        guard let path, let n = map.node(at: path) else { return root }
        return n
    }

    /// A made-up top level: the scanned roots plus the used space outside them.
    private func topLevel(_ map: StorageMap) -> StorageNode {
        var children = map.roots
        if map.notScannedBytes > 0 {
            children.append(StorageNode(name: map.complete ? "macOS and system data" : "macOS, system data and unreadable folders",
                                        path: StorageMapView.systemPath, isDirectory: false, bytes: map.notScannedBytes))
        }
        children.sort { $0.bytes > $1.bytes }
        return StorageNode(name: "Macintosh HD", path: "/", isDirectory: true,
                           bytes: children.reduce(0) { $0 + $1.bytes }, complete: map.complete, children: children)
    }

    /// Marks the made-up "system" tile, which has no folder to reveal.
    static let systemPath = "macclean:system"
}

// MARK: - Header

struct StorageHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Macintosh HD").font(.headline)
                        if let d = model.disk {
                            Text(diskLine(d)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    Spacer()
                    if model.storageScanning {
                        Button("Cancel") { model.cancelStorageScan() }
                            .controlSize(.large)
                    } else {
                        Button {
                            model.scanStorage()
                        } label: {
                            Label(model.storageMap == nil ? "Map Storage" : "Map Again", systemImage: "chart.pie")
                                .frame(minWidth: 110)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                }
                if model.storageScanning {
                    ScanProgressLine(progress: model.storageProgress)
                } else if !model.storageCategories.isEmpty, let d = model.storageMap?.disk ?? model.disk {
                    CategoryBar(categories: model.storageCategories, total: d.total)
                    CategoryLegend(categories: model.storageCategories)
                    HStack {
                        if let t = model.storageMap?.date {
                            Text("Mapped \(t.formatted(.relative(presentation: .named)))")
                                .font(.caption).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Button("Open Storage Settings…") { model.openStorageSettings() }
                            .buttonStyle(.link)
                            .help("System Settings → General → Storage breaks down macOS and system data, which apps can't measure.")
                    }
                }
            }
        }
    }

    private func diskLine(_ d: DiskSpace) -> String {
        var s = "\(Format.bytes(d.available)) free of \(Format.bytes(d.total))"
        if d.purgeable >= 500_000_000 { s += " · \(Format.bytes(d.purgeable)) more macOS can free by itself" }
        return s
    }
}

struct ScanProgressLine: View {
    let progress: StorageProgress?
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 1) {
                Text("Measuring… \((progress?.items ?? 0).formatted()) items")
                    .font(.callout).monospacedDigit()
                Text(Format.tilde(progress?.currentPath ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Categories

enum StoragePalette {
    static let colors: [Color] = [.blue, .purple, .orange, .pink, .green, .teal, .indigo, .yellow, .mint, .cyan, .brown, .red]

    static func color(for c: StorageCategory, at index: Int) -> Color {
        switch c.id {
        case "system": return Color.secondary.opacity(0.45)
        case "other-home": return Color.secondary.opacity(0.25)
        default: return colors[index % colors.count]
        }
    }

    /// A map tile takes the colour of the category it belongs to, so the map and the bar
    /// agree. A folder holding several categories (like ~/Library) is neutral; anything in no
    /// category takes the "other files" colour.
    static func color(for node: StorageNode, categories: [StorageCategory]) -> Color {
        if node.path == StorageMapView.systemPath { return Color.secondary.opacity(0.45) }
        for (i, c) in categories.enumerated() {
            if c.paths.contains(where: { node.path.lowercased() == $0.lowercased() || PathGuard.isInside(node.path, $0) }) {
                return color(for: c, at: i)
            }
        }
        let holdsCategory = categories.contains { c in c.paths.contains { PathGuard.isInside($0, node.path) } }
        return holdsCategory ? Color.secondary.opacity(0.35) : Color.secondary.opacity(0.22)
    }
}

struct CategoryBar: View {
    let categories: [StorageCategory]
    let total: Int64

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(Array(categories.enumerated()), id: \.element.id) { i, c in
                    Rectangle()
                        .fill(StoragePalette.color(for: c, at: i))
                        .frame(width: max(2, geo.size.width * Double(c.bytes) / Double(max(total, 1))))
                        .help("\(c.title): \(Format.bytes(c.bytes))")
                }
                Spacer(minLength: 0)
            }
            .background(Color.secondary.opacity(0.12))
            .clipShape(Capsule())
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityLabel("Storage by category")
        .accessibilityValue(categories.map { "\($0.title) \(Format.bytes($0.bytes))" }.joined(separator: ", "))
    }
}

struct CategoryLegend: View {
    let categories: [StorageCategory]
    private let columns = [GridItem(.adaptive(minimum: 250), spacing: 12, alignment: .leading)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            ForEach(Array(categories.enumerated()), id: \.element.id) { i, c in
                HStack(spacing: 6) {
                    Circle().fill(StoragePalette.color(for: c, at: i)).frame(width: 8, height: 8)
                    Text(c.title).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Format.bytes(c.bytes) + (c.complete ? "" : "+"))
                        .foregroundStyle(.secondary).monospacedDigit()
                        .help(c.complete ? "" : "Some folders couldn't be read, so this may be more.")
                }
                .font(.callout)
            }
        }
    }
}

// MARK: - Breadcrumb

struct Breadcrumb: View {
    let trail: [String]
    let root: StorageNode
    let map: StorageMap
    /// Called with how many trail entries to keep.
    let go: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button { go(max(0, trail.count - 1)) } label: { Image(systemName: "chevron.left").accessibilityLabel("Back") }
                .buttonStyle(.borderless)
                .disabled(trail.isEmpty)
                .help("Back")
                .accessibilityLabel("Back")
            crumb(root.name, keep: 0, isLast: trail.isEmpty)
            ForEach(Array(trail.enumerated()), id: \.offset) { i, path in
                Image(systemName: "chevron.compact.right").foregroundStyle(.tertiary)
                crumb(map.node(at: path)?.name ?? (path as NSString).lastPathComponent, keep: i + 1, isLast: i == trail.count - 1)
            }
            Spacer()
            if let last = trail.last {
                RevealButton(path: last)
            }
        }
        .font(.callout)
    }

    private func crumb(_ title: String, keep: Int, isLast: Bool) -> some View {
        Button(title) { go(keep) }
            .buttonStyle(.borderless)
            .fontWeight(isLast ? .semibold : .regular)
            .foregroundStyle(isLast ? .primary : .secondary)
            .lineLimit(1)
    }
}

struct RevealButton: View {
    @Environment(AppModel.self) private var model
    let path: String
    var body: some View {
        Button { model.reveal(path) } label: { Image(systemName: "magnifyingglass") }
            .buttonStyle(.borderless)
            .help("Reveal in Finder")
            .accessibilityLabel("Reveal in Finder")
            .disabled(path == StorageMapView.systemPath)
    }
}

// MARK: - Treemap

/// One tile: a child, or the folded "smaller items".
struct Tile: Identifiable {
    let id: String
    let name: String
    let bytes: Int64
    let node: StorageNode?
    let color: Color
}

struct TreemapView: View {
    @Environment(AppModel.self) private var model
    let node: StorageNode
    let open: (StorageNode) -> Void
    @State private var hovered: String?

    private var tiles: [Tile] {
        let categories = model.storageCategories
        var out = node.children.map { c in
            Tile(id: c.path, name: c.name, bytes: c.bytes, node: c,
                 color: StoragePalette.color(for: c, categories: categories))
        }
        if node.otherBytes > 0 {
            out.append(Tile(id: "other", name: "\(node.otherCount) smaller item\(node.otherCount == 1 ? "" : "s")",
                            bytes: node.otherBytes, node: nil, color: Color.secondary.opacity(0.15)))
        }
        return out
    }

    var body: some View {
        let tiles = self.tiles
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let rects = Treemap.layout(tiles.map { Double($0.bytes) }, in: CGRect(origin: .zero, size: geo.size))
                Canvas { ctx, _ in
                    for (t, r) in zip(tiles, rects) where r.width >= 1 && r.height >= 1 {
                        let inset = r.insetBy(dx: 1, dy: 1)
                        let shape = Path(roundedRect: inset, cornerRadius: min(6, inset.width / 4, inset.height / 4))
                        ctx.fill(shape, with: .color(t.color))
                        if hovered == t.id { ctx.stroke(shape, with: .color(.primary.opacity(0.8)), lineWidth: 2) }
                        if inset.width > 70 && inset.height > 34 {
                            let label = Text("\(t.name)\n").font(.caption.weight(.semibold)) + Text(Format.bytes(t.bytes)).font(.caption2)
                            ctx.draw(label.foregroundStyle(.primary),
                                     in: inset.insetBy(dx: 6, dy: 5))
                        }
                    }
                }
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): hovered = zip(tiles, rects).first { $0.1.contains(p) }?.0.id
                    case .ended: hovered = nil
                    }
                }
                .onTapGesture { p in
                    if let t = zip(tiles, rects).first(where: { $0.1.contains(p) })?.0, let n = t.node { open(n) }
                }
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel("Map of \(node.name)")
            .accessibilityValue("The list below has the same items.")

            Text(hoverText(tiles))
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                .lineLimit(1).truncationMode(.middle)
        }
    }

    private func hoverText(_ tiles: [Tile]) -> String {
        guard let id = hovered, let t = tiles.first(where: { $0.id == id }) else {
            return "Click a folder to open it."
        }
        var s = "\(t.name) — \(Format.bytes(t.bytes))"
        if let n = t.node, n.canOpen { s += " · click to open" }
        return s
    }
}

// MARK: - List

struct StorageList: View {
    let node: StorageNode
    let open: (StorageNode) -> Void

    var body: some View {
        Card {
            VStack(spacing: 0) {
                ForEach(Array(node.children.enumerated()), id: \.element.id) { i, c in
                    StorageRow(child: c, parentBytes: node.bytes, open: open)
                    if i < node.children.count - 1 || node.otherBytes > 0 { Divider() }
                }
                if node.otherBytes > 0 {
                    HStack {
                        Image(systemName: "ellipsis.circle").foregroundStyle(.secondary).frame(width: 22)
                        Text("\(node.otherCount) smaller item\(node.otherCount == 1 ? "" : "s")").foregroundStyle(.secondary)
                        Spacer()
                        Text(Format.bytes(node.otherBytes)).foregroundStyle(.secondary).monospacedDigit()
                        Color.clear.frame(width: 44, height: 1)
                    }
                    .padding(.vertical, 7)
                }
                if node.children.isEmpty && node.otherBytes == 0 {
                    Text("Nothing here.").foregroundStyle(.secondary).padding()
                }
            }
        }
    }
}

struct StorageRow: View {
    let child: StorageNode
    let parentBytes: Int64
    let open: (StorageNode) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(child.name).lineLimit(1).truncationMode(.middle)
                GeometryReader { geo in
                    Capsule().fill(Color.accentColor.opacity(0.6))
                        .frame(width: max(2, geo.size.width * Double(child.bytes) / Double(max(parentBytes, 1))))
                }
                .frame(height: 4)
            }
            Spacer(minLength: 12)
            Text(Format.bytes(child.bytes) + (child.complete ? "" : "+"))
                .monospacedDigit().foregroundStyle(.secondary)
                .help(child.complete ? "" : "Some folders inside couldn't be read, so this may be more.")
            RevealButton(path: child.path)
            Image(systemName: "chevron.right")
                .foregroundStyle(child.canOpen ? .secondary : .quaternary)
                .frame(width: 12)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture { open(child) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(child.canOpen ? .isButton : [])
        .accessibilityAction { open(child) }
    }

    private var icon: String {
        if child.path == StorageMapView.systemPath { return "gearshape" }
        if child.isPackage { return child.name.hasSuffix(".app") ? "app" : "shippingbox" }
        return child.isDirectory ? "folder" : "doc"
    }
}

struct StorageEmptyState: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.pie").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("See what fills your disk").font(.title3.weight(.semibold))
            Text("MacClean measures your home folder and Applications and shows them as a map you can open folder by folder. It only reads: nothing is moved or deleted from here.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 440)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
    }
}
