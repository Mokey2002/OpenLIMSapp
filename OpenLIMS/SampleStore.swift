import Foundation
import Observation

@MainActor
@Observable
final class SampleStore {
    private(set) var samples: [Sample] = []
    private(set) var loadError: String?
    private let fileURL: URL?

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        reload()
    }

    func reload() {
        do {
            let url = try storageURL()
            do {
                let data = try Data(contentsOf: url)
                samples = try JSONDecoder().decode([Sample].self, from: data)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                try write(Sample.demoSamples(), to: url)
            }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    func matchingSamples(query: String, status: SampleStatus?) -> [Sample] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return samples.filter { sample in
            (status == nil || sample.status == status)
                && (query.isEmpty || sample.name.localizedStandardContains(query)
                    || sample.accession.localizedStandardContains(query)
                    || sample.material.title.localizedStandardContains(query))
        }
        .sorted {
            if $0.receivedAt == $1.receivedAt { return $0.number > $1.number }
            return $0.receivedAt > $1.receivedAt
        }
    }

    @discardableResult
    func addSample(
        name: String, material: SampleMaterial, receivedAt: Date, notes: String
    ) throws -> Sample {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw StoreError.missingName }
        let sample = Sample(
            id: UUID(),
            number: (samples.map(\.number).max() ?? 1000) + 1,
            name: name,
            material: material,
            receivedAt: receivedAt,
            status: .received,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        try save(samples + [sample])
        return sample
    }

    func updateStatus(_ status: SampleStatus, for id: UUID) throws {
        guard let index = samples.firstIndex(where: { $0.id == id }) else {
            throw StoreError.sampleMissing
        }
        var updated = samples
        updated[index].status = status
        try save(updated)
    }

    private func save(_ records: [Sample]) throws {
        guard loadError == nil else { throw StoreError.storageUnavailable }
        try write(records, to: storageURL())
    }

    private func write(_ records: [Sample], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(records)
        try data.write(to: url, options: .atomic)
        samples = records
    }

    private func storageURL() throws -> URL {
        if let fileURL { return fileURL }
        return try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        .appendingPathComponent("OpenLIMS", isDirectory: true)
        .appendingPathComponent("samples.json")
    }

    private enum StoreError: LocalizedError {
        case missingName, sampleMissing, storageUnavailable

        var errorDescription: String? {
            switch self {
            case .missingName: "Enter a sample name."
            case .sampleMissing: "This sample could not be found."
            case .storageUnavailable: "Reload the sample library before making changes."
            }
        }
    }
}
