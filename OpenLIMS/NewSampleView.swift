import SwiftUI

struct NewSampleView: View {
    let store: SampleStore
    let onSave: (Sample) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var material = SampleMaterial.water
    @State private var receivedAt = Date.now
    @State private var notes = ""
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Sample information") {
                    TextField("Sample name", text: $name)
                        .textInputAutocapitalization(.sentences)
                    Picker("Material", selection: $material) {
                        ForEach(SampleMaterial.allCases) { material in
                            Text(material.title).tag(material)
                        }
                    }
                    DatePicker("Received", selection: $receivedAt, in: ...Date.now, displayedComponents: .date)
                }

                Section("Notes") {
                    TextField("Optional notes", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("New sample")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Couldn't save sample", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    private func save() {
        do {
            let sample = try store.addSample(
                name: name, material: material, receivedAt: receivedAt, notes: notes
            )
            dismiss()
            onSave(sample)
        } catch {
            saveError = error.localizedDescription
        }
    }
}
