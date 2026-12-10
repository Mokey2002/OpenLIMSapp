import SwiftUI

struct SamplesView: View {
    let store: SampleStore
    @State private var query = ""
    @State private var selectedStatus: SampleStatus?
    @State private var path: [UUID] = []
    @State private var showingNewSample = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    heading

                    if let error = store.loadError {
                        ContentUnavailableView {
                            Label("Samples unavailable", systemImage: "externaldrive.badge.exclamationmark")
                        } description: {
                            Text(error)
                        } actions: {
                            Button("Reload samples") { store.reload() }
                                .buttonStyle(.borderedProminent)
                        }
                    } else {
                        searchField
                        filters
                        sampleList
                    }
                }
                .frame(maxWidth: 640)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Label("OpenLIMS", systemImage: "testtube.2")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color("AccentColor"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        searchFocused = false
                        showingNewSample = true
                    } label: {
                        Label("New sample", systemImage: "plus.circle.fill")
                            .labelStyle(.iconOnly)
                            .font(.title2)
                    }
                    .disabled(store.loadError != nil)
                }
            }
            .navigationDestination(for: UUID.self) { id in
                SampleDetailView(store: store, sampleID: id)
            }
        }
        .sheet(isPresented: $showingNewSample) {
            NewSampleView(store: store) { sample in
                query = ""
                selectedStatus = nil
                path.append(sample.id)
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Samples")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Demo workspace · On-device storage")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search samples", text: $query)
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit { searchFocused = false }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Label("Clear search", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, query.isEmpty ? 14 : 0)
        .frame(minHeight: 48)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                filterButton("All", status: nil, count: store.samples.count)
                ForEach(SampleStatus.allCases) { status in
                    filterButton(
                        status.title, status: status,
                        count: store.samples.filter { $0.status == status }.count
                    )
                }
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityLabel("Filter by status")
    }

    private func filterButton(_ title: String, status: SampleStatus?, count: Int) -> some View {
        let isSelected = selectedStatus == status

        return Button {
            selectedStatus = status
        } label: {
            HStack(spacing: 6) {
                Text(title)
                Text(count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 13)
            .frame(minHeight: 44)
            .foregroundStyle(isSelected ? Color("AccentColor") : Color.primary)
            .background(
                isSelected ? Color("AccentColor").opacity(0.14) : Color(uiColor: .secondarySystemGroupedBackground),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var sampleList: some View {
        let samples = store.matchingSamples(query: query, status: selectedStatus)

        return VStack(alignment: .leading, spacing: 10) {
            if samples.isEmpty {
                ContentUnavailableView {
                    Label("No matching samples", systemImage: "magnifyingglass")
                } description: {
                    Text("Try another search or status.")
                } actions: {
                    Button("Clear search and filter") {
                        query = ""
                        selectedStatus = nil
                        searchFocused = false
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                Text("Sample records")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                LazyVStack(spacing: 1) {
                    ForEach(samples) { sample in
                        NavigationLink(value: sample.id) {
                            SampleRow(sample: sample)
                        }
                        .buttonStyle(.plain)
                        .background(Color(uiColor: .secondarySystemGroupedBackground))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18))
            }
        }
        .padding(.bottom, 20)
    }
}

private struct SampleRow: View {
    let sample: Sample

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: sample.material.symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color("AccentColor"))
                .frame(width: 40, height: 40)
                .background(Color("AccentColor").opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(sample.accession)
                    .font(.caption.monospaced().weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(sample.name)
                    .font(.headline)
                Text(sample.receivedAt, format: .dateTime.month(.abbreviated).day().year())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                StatusBadge(status: sample.status)
                    .padding(.top, 3)
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 12)
                .accessibilityHidden(true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct StatusBadge: View {
    let status: SampleStatus

    private var color: Color {
        switch status {
        case .received: .blue
        case .inProgress: .orange
        case .completed: Color("AccentColor")
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(status.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(color.opacity(0.13), in: Capsule())
    }
}
