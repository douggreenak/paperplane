import Foundation
import PaperplaneCore

/// Sorts found flights into those that can be added directly and those that need a person.
struct ImportReview {
    enum State: Equatable {
        case ready(Flight)
        /// The source didn't give both times.
        case needsTimes
        case alreadyAdded
        /// An airport code isn't in the table, or has no time zone.
        case needsAttention
    }

    struct Row: Identifiable {
        var candidate: ImportCandidate
        var state: State
        var id: UUID { candidate.id }
    }

    var rows: [Row]

    init(_ candidates: [ImportCandidate], existing: [Flight], airports: AirportDatabase) {
        var known = existing
        rows = candidates.map { candidate in
            if known.contains(where: { candidate.duplicates($0, using: airports) }) {
                return Row(candidate: candidate, state: .alreadyAdded)
            }
            let result = candidate.draft(using: airports)
            guard let flight = result.draft.makeFlight() else {
                return Row(candidate: candidate, state: .needsAttention)
            }
            if result.timesAreGuessed { return Row(candidate: candidate, state: .needsTimes) }
            // The same flight can appear twice in one file.
            known.append(flight)
            return Row(candidate: candidate, state: .ready(flight))
        }
    }

    var ready: [(flight: Flight, notes: String)] {
        rows.compactMap { row in
            if case .ready(let flight) = row.state { (flight, row.candidate.notes) } else { nil }
        }
    }
}
