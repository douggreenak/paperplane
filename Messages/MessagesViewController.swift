import Messages
import PaperplaneCore
import SwiftUI
import UIKit

/// Lists upcoming flights, and puts the one tapped into the conversation.
final class MessagesViewController: MSMessagesAppViewController {
    private var host: UIHostingController<FlightPicker>?

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        show()
    }

    private func show() {
        let flights = GlanceFlight.upcoming(in: GlanceStore.load(), at: .now)
        let picker = FlightPicker(flights: flights) { [weak self] flight in self?.send(flight) }
        if let host {
            host.rootView = picker
            return
        }
        let controller = UIHostingController(rootView: picker)
        addChild(controller)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: view.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        controller.didMove(toParent: self)
        host = controller
    }

    private func send(_ flight: GlanceFlight) {
        let layout = MSMessageTemplateLayout()
        layout.caption = flight.messageCaption
        layout.subcaption = flight.messageStatus(at: .now)
        layout.trailingSubcaption = flight.messageSubcaption
        let message = MSMessage()
        message.layout = layout
        message.summaryText = flight.messageText(at: .now)
        activeConversation?.insert(message) { _ in }
        dismiss()
    }
}

struct FlightPicker: View {
    let flights: [GlanceFlight]
    let send: (GlanceFlight) -> Void

    var body: some View {
        if flights.isEmpty {
            ContentUnavailableView(
                "No Flights", systemImage: "airplane",
                description: Text("Open Paperplane once to add the flights you want to send."))
        } else {
            List(flights) { flight in
                Button {
                    send(flight)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(flight.messageCaption).font(.headline)
                        Text(flight.messageStatus(at: .now)).font(.subheadline).foregroundStyle(.secondary)
                        Text(flight.messageSubcaption).font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
