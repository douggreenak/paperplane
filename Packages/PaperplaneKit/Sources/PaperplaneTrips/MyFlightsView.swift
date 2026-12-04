import PaperplaneCore
import PaperplaneUI
import SwiftData
import SwiftUI

/// Placeholder for the My Flights tab. Adding flights arrives with issues #16 to #18.
public struct MyFlightsView: View {
    @Query(sort: \FollowedFlight.departure) private var records: [FollowedFlight]

    public init() {}

    public var body: some View {
        NavigationStack {
            Group {
                if records.isEmpty {
                    ContentUnavailableView(
                        "No Flights Yet",
                        systemImage: "airplane.departure",
                        description: Text("Adding flights is coming in a later phase.")
                    )
                } else {
                    List(records) { record in
                        VStack(alignment: .leading, spacing: Spacing.xSmall) {
                            Text(record.number).font(.headline)
                            Text(record.departure, format: .dateTime.month().day().hour().minute())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("My Flights")
        }
    }
}
