import Foundation
import PaperplaneCore

/// The public page behind a share link. It shows the flight and where it is, and nothing from the booking or notes.
enum SharePage {
    static func escape(_ text: String) -> String {
        var out = ""
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(character)
            }
        }
        return out
    }

    private static func clock(_ date: Date, at airport: Airport) -> String {
        var style = Date.FormatStyle.dateTime.weekday().month().day().hour().minute().timeZone()
        style.timeZone = airport.timeZone ?? WallClock.utc
        style.locale = Locale(identifier: "en_US")
        return date.formatted(style)
    }

    static func html(_ flight: Flight, observation: FlightObservation?, now: Date) -> String {
        let origin = flight.origin.airport
        let destination = flight.destination.airport
        let state =
            if flight.status == .cancelled {
                "Cancelled"
            } else if observation?.divertedTo != nil {
                "Diverted"
            } else if observation?.landed != nil {
                observation?.landingIsAssumed == true ? "Probably landed" : "Landed"
            } else if observation?.departed != nil || observation?.aircraft?.onGround == false {
                "In the air"
            } else {
                "Not yet seen departing"
            }
        var rows: [(String, String)] = [("Status", state)]
        if let time = flight.origin.times.scheduled ?? flight.departureTime {
            rows.append(("Scheduled departure", clock(time, at: origin)))
        }
        if let departed = observation?.departed { rows.append(("Seen airborne", clock(departed, at: origin))) }
        if observation?.departed == nil, let delay = observation?.prediction?.delay, delay > 0 {
            rows.append(("Estimated delay", "about \(Int(delay / 60)) minutes"))
        }
        if let time = flight.destination.times.scheduled ?? flight.arrivalTime {
            rows.append(("Scheduled arrival", clock(time, at: destination)))
        }
        if let landed = observation?.landed {
            rows.append(("Landed", clock(landed, at: destination)))
        } else if let estimate = observation?.estimatedArrival {
            rows.append(("Estimated arrival", clock(estimate, at: destination)))
        }
        if let aircraft = observation?.aircraft, observation?.landed == nil {
            let minutes = max(0, Int(now.timeIntervalSince(aircraft.positionTime) / 60))
            let height =
                aircraft.altitude.map { ", \(Int(($0 / UnitConversion.metersPerFoot / 100).rounded()) * 100) ft" } ?? ""
            let place = String(
                format: "%.2f, %.2f", aircraft.coordinate.latitude, aircraft.coordinate.longitude)
            rows.append(("Last position", "\(place)\(height), \(minutes) min ago"))
        }
        let title = "\(flight.number) \(origin.code) → \(destination.code)"
        let body = rows.map { "<tr><th>\(escape($0.0))</th><td>\(escape($0.1))</td></tr>" }.joined()
        return """
            <!DOCTYPE html>
            <html lang="en"><head><meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <meta http-equiv="refresh" content="120">
            <title>\(escape(title))</title>
            <style>
            body{font:17px -apple-system,system-ui,sans-serif;max-width:34rem;margin:2rem auto;padding:0 1rem}
            th{text-align:left;font-weight:normal;opacity:.6;padding:.35rem 1rem .35rem 0;vertical-align:top}
            footer{margin-top:2rem;font-size:13px;opacity:.6}
            @media(prefers-color-scheme:dark){body{background:#000;color:#fff}}
            </style></head><body>
            <h1>\(escape(title))</h1>
            <p>\(escape(origin.city ?? origin.name)) to \(escape(destination.city ?? destination.name))</p>
            <table>\(body)</table>
            <footer>Shared from Paperplane. Positions come from free community feeds and may be late, missing or wrong.
            Check with the airline before relying on any of this.</footer>
            </body></html>
            """
    }
}
