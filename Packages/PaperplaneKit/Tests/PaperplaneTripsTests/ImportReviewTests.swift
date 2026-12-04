import Foundation
import PaperplaneCore
import Testing

@testable import PaperplaneTrips

struct ImportReviewTests {
    @Test func sortsCandidates() {
        let day = Date(timeIntervalSince1970: 1_796_860_800)
        let timed = ImportCandidate(
            number: "AS65", originCode: "ANC", destinationCode: "SEA", departure: .wall(day + 28_800),
            arrival: .wall(day + 45_000))
        var again = timed
        again.id = UUID()
        let untimed = ImportCandidate(number: "AS66", originCode: "SEA", destinationCode: "ANC", day: day)
        let unknown = ImportCandidate(number: "AS67", originCode: "QQQ", destinationCode: "ANC")
        let review = ImportReview([timed, again, untimed, unknown], existing: [], airports: .bundled)
        #expect(review.ready.count == 1)
        #expect(review.rows.map(\.state).dropFirst() == [.alreadyAdded, .needsTimes, .needsAttention])
    }
}
