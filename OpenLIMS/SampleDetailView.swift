import SwiftUI

struct SampleDetailView: View {
    let store: SampleStore
    let sampleID: UUID
    @State private var saveError: String?

    var body: some View {
        Group {
            if let sample = store.samples.first(where: { $0.id == sampleID }) {
                Form {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(sample.accession)
                                .font(.subheadline.monospaced())
                                .foregroundStyle(.secondary)
                            Text(sample.name)
                                .font(.title2.bold())
                                .accessibilityAddTraits(.isHeader)
                            StatusBadge(status: sample.status)
                        }
                        .padding(.vertical, 8)
                        .textSelection(.enabled)
                    }

                    Section("Sample information") {
                        LabeledContent("Material", value: sample.material.title)
                        LabeledContent("Received", value: sample.receivedAt.formatted(date: .abbreviated, time: .omitted))
                        Picker("Status", selection: statusBinding(sample.status)) {
                            ForEach(SampleStatus.allCases) { status in
                                Text(status.title).tag(status)
                            }
                        }
                    }

                    Section("Notes") {
                        if sample.notes.isEmpty {
                            Text("No notes")
                                .foregroundStyle(.secondary)
                        } else {
                            Text(sample.notes)
                                .textSelection(.enabled)
                        }
                    }
                }
            } else {
                ContentUnavailableView("Sample unavailable", systemImage: "exclamationmark.circle")
            }
        }
        .navigationTitle("Sample details")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn't update status", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    private func statusBinding(_ status: SampleStatus) -> Binding<SampleStatus> {
        Binding {
            store.samples.first(where: { $0.id == sampleID })?.status ?? status
        } set: { updated in
            do {
                try store.updateStatus(updated, for: sampleID)
            } catch {
                saveError = error.localizedDescription
            }
        }
    }
}
