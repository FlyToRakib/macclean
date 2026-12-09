import MacCleanCore
import SwiftUI

/// Apple's own data, measured, with the Apple way to reduce each. MacClean deletes none of it.
struct AppleDataView: View {
    @Environment(AppModel.self) private var model

    private var measured: [(AppleDataGuide, AppleDataMeasurement)] {
        model.appleGuides.compactMap { g in model.appleMeasurements[g.kind].map { (g, $0) } }
    }
    private var present: [(AppleDataGuide, AppleDataMeasurement)] {
        measured.filter { $0.1.found || ($0.0.needsFullDiskAccess && model.fullDiskAccess == .missing) }
            .sorted { $0.1.bytes > $1.1.bytes }
    }
    private var absent: [AppleDataGuide] {
        measured.filter { !($0.1.found || ($0.0.needsFullDiskAccess && model.fullDiskAccess == .missing)) }.map(\.0)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                Text("This data belongs to Apple's apps. Deleting it by hand can break them, so MacClean never touches it. Each card shows how much space it takes and the Apple way to reduce it.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if model.appleLoading && measured.isEmpty {
                    HStack { ProgressView().controlSize(.small); Text("Measuring…").foregroundStyle(.secondary) }
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                } else {
                    ForEach(present, id: \.0.id) { g, m in AppleDataCard(guide: g, measurement: m) }
                    if !absent.isEmpty {
                        Text("Not on this Mac: " + absent.map(\.title).joined(separator: ", ") + ".")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(20)
        }
        .task { if model.appleMeasurements.isEmpty { model.measureAppleData() } }
    }

    private var header: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Data").font(.headline)
                    let total = present.reduce(Int64(0)) { $0 + ($1.0.kind == .localSnapshots ? 0 : $1.1.bytes) }
                    Text(measured.isEmpty ? "Photos, Messages, Mail, backups and more"
                         : "\(Format.bytes(total)) in Apple's apps and features")
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Button {
                    model.measureAppleData()
                } label: {
                    HStack(spacing: 6) {
                        if model.appleLoading { ProgressView().controlSize(.small) }
                        Text(model.appleLoading ? "Measuring…" : "Measure Again")
                    }
                    .frame(minWidth: 110)
                }
                .controlSize(.large)
                .disabled(model.appleLoading)
                Button("Storage Settings") { model.openStorageSettings() }
                    .controlSize(.large)
                    .help("System Settings → General → Storage, which also shows System Data")
            }
        }
    }
}

struct AppleDataCard: View {
    @Environment(AppModel.self) private var model
    let guide: AppleDataGuide
    let measurement: AppleDataMeasurement
    @State private var expanded = false

    private var blocked: Bool { guide.needsFullDiskAccess && model.fullDiskAccess == .missing }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: guide.symbol).foregroundStyle(.secondary).frame(width: 20)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(guide.title).font(.headline)
                        if let d = measurement.detail { Text(d).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Text(sizeText).font(.title3.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(blocked ? .secondary : .primary)
                }
                Text(guide.about).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if blocked {
                    Text("macOS hides this folder until MacClean has Full Disk Access.")
                        .font(.caption).foregroundStyle(Color.warningText)
                } else if !measurement.complete {
                    Text("Some of it couldn't be read, so it may be bigger. Full Disk Access lets MacClean measure all of it.")
                        .font(.caption).foregroundStyle(Color.warningText)
                }
                if expanded {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(guide.steps.enumerated()), id: \.offset) { i, s in
                            Text("\(i + 1). \(s)").font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.leading, 30)
                }
                HStack {
                    Button(expanded ? "Hide Steps" : "How to Reduce It") { withAnimation { expanded.toggle() } }
                        .buttonStyle(.borderless)
                    Spacer()
                    ForEach(availableActions, id: \.self) { a in
                        Button(a.title) { model.perform(a) }
                    }
                }
            }
        }
    }

    private var sizeText: String {
        if (blocked && !measurement.found) || (!measurement.complete && measurement.bytes == 0) { return "—" }
        return Format.bytes(measurement.bytes) + (measurement.complete ? "" : " or more")
    }

    private var availableActions: [AppleDataGuide.Action] {
        guide.actions.filter { a in
            if case .openApp(let id, _) = a { return model.isInstalled(id) }
            return true
        }
    }
}
