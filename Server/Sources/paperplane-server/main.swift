import Foundation
import PaperplaneServerKit

let environment = ProcessInfo.processInfo.environment
let arguments = Array(CommandLine.arguments.dropFirst())

let usage = """
    usage: paperplane-server [serve]
           paperplane-server restore <backup file>

    Settings are read from PAPERPLANE_* environment variables. See Server/README.md.
    """

do {
    let configuration = try Configuration(environment: environment)
    switch arguments.first ?? "serve" {
    case "serve":
        try await Launch.serve(configuration, environment: environment)
    case "restore" where arguments.count == 2:
        try Store.restore(from: URL(fileURLWithPath: arguments[1]), to: configuration.dataDirectory)
        print("Restored into \(configuration.dataDirectory.path)")
    default:
        print(usage)
        exit(2)
    }
} catch {
    FileHandle.standardError.write(Data("paperplane-server: \(error)\n".utf8))
    exit(1)
}
