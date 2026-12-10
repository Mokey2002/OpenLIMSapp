import Foundation

enum SampleStatus: String, CaseIterable, Codable, Identifiable {
    case received
    case inProgress
    case completed

    var id: Self { self }

    var title: String {
        switch self {
        case .received: "Received"
        case .inProgress: "In progress"
        case .completed: "Completed"
        }
    }
}

enum SampleMaterial: String, CaseIterable, Codable, Identifiable {
    case water
    case soil
    case other

    var id: Self { self }

    var title: String {
        switch self {
        case .water: "Water"
        case .soil: "Soil"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .water: "drop"
        case .soil: "leaf"
        case .other: "shippingbox"
        }
    }
}

struct Sample: Identifiable, Codable {
    let id: UUID
    let number: Int
    let name: String
    let material: SampleMaterial
    let receivedAt: Date
    var status: SampleStatus
    let notes: String

    var accession: String { "OL-\(number)" }

    static func demoSamples(now: Date = .now) -> [Sample] {
        let records: [(String, SampleMaterial, SampleStatus, String)] = [
            ("North tank water", .water, .received, "Collected from the north holding tank during the morning inspection."),
            ("West garden soil", .soil, .inProgress, "Composite sample from three locations in the west garden."),
            ("Tap water check", .water, .received, "Routine sample from the utility room tap."),
            ("Courtyard soil", .soil, .completed, "Routine sample from the east planter."),
            ("Rainwater collection", .water, .inProgress, "Collected from the roof runoff tank."),
            ("Potting mix", .soil, .completed, "Reference sample from a sealed bag.")
        ]

        return records.enumerated().map { index, record in
            Sample(
                id: UUID(),
                number: 1048 - index,
                name: record.0,
                material: record.1,
                receivedAt: now.addingTimeInterval(-Double(index) * 43_200),
                status: record.2,
                notes: record.3
            )
        }
    }
}
