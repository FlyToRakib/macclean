import MacCleanCore
import SwiftUI

struct ConfirmSheet: View {
    @Environment(AppModel.self) private var model
    let items: [ItemScan]
    let confirm: ([SafeItem]) -> Void
    let cancel: () -> Void
    @State private var understood = false

    private var total: Int64 { items.reduce(0) { $0 + $1.size.bytes } }
    private var permanent: Bool { model.permanentDelete }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: permanent ? "exclamationmark.triangle.fill" : "trash")
                    .font(.largeTitle)
                    .foregroundStyle(permanent ? .red : .accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(permanent ? "Delete \(Format.bytes(total)) permanently?" : "Move \(Format.bytes(total)) to the Trash?")
                        .font(.title2.weight(.semibold))
                    Text(permanent
                         ? "These files are deleted right away and can't be recovered."
                         : "You can put everything back from History until you empty the Trash. The space is freed when you empty it.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(items) { s in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.item.label).font(.body.weight(.medium))
                                Text(Format.tilde(s.path)).font(.caption).foregroundStyle(.tertiary)
                                    .lineLimit(1).truncationMode(.middle)
                                Text(s.item.note).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Format.bytes(s.size.bytes)).monospacedDigit()
                        }
                        .padding(.vertical, 8)
                        Divider()
                    }
                    HStack {
                        Text("Total").font(.headline)
                        Spacer()
                        Text(Format.bytes(total)).font(.headline).monospacedDigit()
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 4)
            }
            .frame(maxHeight: 300)

            Text("Quit the apps that use these caches before you continue. Anything an app is still using is left where it is.")
                .font(.caption).foregroundStyle(.secondary)

            if permanent {
                Toggle("I understand these files can't be recovered", isOn: $understood)
                    .toggleStyle(.checkbox)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(permanent ? "Delete Permanently" : "Move to Trash") {
                    confirm(items.map(\.item))
                }
                .buttonStyle(.borderedProminent)
                .tint(permanent ? .red : .accentColor)
                .disabled(items.isEmpty || (permanent && !understood))
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}
