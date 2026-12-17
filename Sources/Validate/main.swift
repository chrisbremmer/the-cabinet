import CabinetCore
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.contains("--help") {
    print("Usage: cabinet-validate [--strict] [PROJECT_OR_CABINET_JSON ...]")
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
