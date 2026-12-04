import PaperplaneCore
import SwiftUI

struct AirportPicker: View {
    @Environment(\.dismiss) private var dismiss
    let airports: AirportDatabase
    let pick: (Airport) -> Void
    @State private var text = ""
    @State private var results: [Airport] = []

    var body: some View {
        List(results, id: \.self) { airport in
            Button {
                pick(airport)
                dismiss()
            } label: {
                HStack {
                    Text(airport.code).font(.headline.monospaced()).frame(width: 48, alignment: .leading)
                    VStack(alignment: .leading) {
                        Text(airport.name)
                        if let city = airport.city {
                            Text(city).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .overlay {
            if results.isEmpty {
                ContentUnavailableView(
                    "Find an Airport", systemImage: "magnifyingglass",
                    description: Text("Type a city, name or airport code."))
            }
        }
        .searchable(text: $text, prompt: "City, name or code")
        .autocorrectionDisabled()
        .onChange(of: text) { results = airports.search(text) }
        .navigationTitle("Airport")
    }
}
