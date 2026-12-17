import CabinetCore
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.contains("--help") {
    print("Usage: cabinet-validate [--strict] [PROJECT_OR_CABINET_JSON ...]")
    print("       cabinet-validate --council-games | --publish-council REPORT_JSON")
    exit(0)
}
if arguments.first == "--council-games" || arguments.first == "--publish-council" {
    let root = URL.applicationSupportDirectory.appendingPathComponent("The Cabinet", isDirectory: true)
    do {
        if arguments == ["--council-games"] {
            let games = try CouncilReport.candidates(root: root)
            print(String(decoding: try JSONEncoder().encode(games), as: UTF8.self))
        } else if arguments.first == "--publish-council", arguments.count == 2 {
            try CouncilReport.publish(URL(fileURLWithPath: arguments[1]).standardizedFileURL, root: root)
            print("Published council reviews locally.")
        } else {
            exit(2)
        }
    } catch {
        FileHandle.standardError.write(Data("Council: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
    exit(0)
}
let paths = arguments.filter { $0 != "--strict" }
var failed = false
for path in paths.isEmpty ? ["."] : paths {
    do {
        let id = try ManifestValidator.validate(URL(fileURLWithPath: path), strict: arguments.contains("--strict"))
        print("Valid — \(id)")
    } catch {
        FileHandle.standardError.write(Data("\(path): \(error.localizedDescription)\n".utf8))
        failed = true
    }
}
exit(failed ? 1 : 0)
