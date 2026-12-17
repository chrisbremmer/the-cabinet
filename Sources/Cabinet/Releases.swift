import SwiftUI
import CabinetCore

struct Release: Decodable, Identifiable {
    var id: Int
    var tag_name: String
    var body: String?
    var draft: Bool
    var prerelease: Bool
    var assets: [Asset]
    struct Asset: Decodable, Identifiable {
        var id: Int
        var name: String
        var size: Int
        var digest: String?
        var hash: String? {
            guard let digest, digest.hasPrefix("sha256:"), digest.count == 71,
                  digest.dropFirst(7).allSatisfy(\.isHexDigit) else { return nil }
            return String(digest.dropFirst(7)).lowercased()
        }
        var eligible: Bool {
            id > 0 && (32768...8388608).contains(size) && hash != nil &&
                ["gb", "gbc"].contains((name as NSString).pathExtension.lowercased())
        }
    }
}

enum ReleaseFailure: LocalizedError {
    case invalid
    var errorDescription: String? {
        "GitHub could not provide a verified response. Check connectivity, public repository access and API limits."
    }
}

private final class GitHub: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let url = request.url
        let allowed = url?.scheme == "https" && url?.port == nil && url?.host == "release-assets.githubusercontent.com"
        completionHandler(allowed ? request : nil)
    }

    func get(_ repository: String, asset: Release.Asset? = nil) async throws -> Data {
        guard repository.range(of: #"^https://github\.com/[\w-]+/[\w.-]+$"#, options: .regularExpression) != nil,
              let repo = URL(string: repository), repo.pathComponents.count == 3 else { throw ReleaseFailure.invalid }
        var path = "https://api.github.com/repos\(repo.path)/releases"
        if let asset {
            guard asset.eligible else { throw ReleaseFailure.invalid }
            path += "/assets/\(asset.id)"
        }
        guard let url = URL(string: path) else { throw ReleaseFailure.invalid }
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue("The-Cabinet-macOS", forHTTPHeaderField: "User-Agent")
        request.setValue(asset == nil ? "application/vnd.github+json" : "application/octet-stream", forHTTPHeaderField: "Accept")
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ReleaseFailure.invalid }
        var data = Data()
        let limit = asset?.size ?? 4 << 20
        for try await byte in stream {
            guard data.count < limit else { throw ReleaseFailure.invalid }
            data.append(byte)
        }
        if let asset, data.count != asset.size { throw ReleaseFailure.invalid }
        return data
    }
}

extension Library {
    func availableRelease(_ game: Game) -> String? {
        guard let repository = game.repository, let latest = releases[repository]?.first(where: { !$0.prerelease }) else { return nil }
        let known = Set(game.builds.map(\.sha256))
        return latest.assets.contains { $0.eligible && !known.contains($0.hash ?? "") } ? latest.tag_name : nil
    }

    func enabled(_ game: Game) -> Bool {
        guard let repo = game.repository else { return false }
        return prefs.releaseChecks.contains(repo)
    }

    func check(_ game: Game) {
        guard let repo = game.repository, checking.insert(repo).inserted else { return }
        releaseError[repo] = nil
        Task {
            defer { checking.remove(repo) }
            do {
                let json = try await GitHub().get(repo)
                releases[repo] = try JSONDecoder().decode([Release].self, from: json).filter { !$0.draft }
            } catch { releaseError[repo] = error.localizedDescription }
        }
    }

    func download(_ asset: Release.Asset, of release: Release, game: Game) {
        guard let repo = game.repository, let hash = asset.hash, checking.insert(repo).inserted else { return }
        releaseError[repo] = nil
        Task {
            defer { checking.remove(repo) }
            do {
                let data = try await GitHub().get(repo, asset: asset)
                let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gbc")
                try data.write(to: file, options: .withoutOverwriting)
                defer { try? FileManager.default.removeItem(at: file) }
                catalog = try await store.importROM(file, gameID: game.id, version: release.tag_name,
                    channel: release.prerelease ? "prerelease" : "stable", expectedSHA256: hash)
                selected[game.id] = hash
                if case let .releases(current) = panel, current.id == game.id { panel = nil }
            } catch { releaseError[repo] = error.localizedDescription }
        }
    }
}

struct ReleaseSheet: View {
    @Environment(Library.self) private var model
    let game: Game
    var body: some View {
        if let repo = game.repository {
            SheetBody("GitHub releases") {
                Text(repo).textSelection(.enabled)
                Text("Checks contact GitHub anonymously. Only ROMs with a published SHA-256 can be imported.").foregroundStyle(Color.muted)
                Toggle("Check this repository at launch", isOn: Binding(
                    get: { model.enabled(game) }, set: { _ in model.prefs.releaseChecks.toggle(repo) }))
                HStack {
                    Button("Check now") { model.check(game) }.buttonStyle(ActionStyle(compact: true))
                    if model.checking.contains(repo) { ProgressView().controlSize(.small) }
                }
                if let problem = model.releaseError[repo] { Text(problem).foregroundStyle(Color.honey) }
                ScrollView {
                    if let releases = model.releases[repo] {
                        if releases.isEmpty { Text("No published releases yet.").padding() }
                        ForEach(releases) { release in
                            VStack(alignment: .leading, spacing: 12) {
                                Text(release.tag_name + (release.prerelease ? " · Prerelease" : "")).font(.display(18))
                                ForEach(release.assets.filter(\.eligible)) { asset in
                                    if game.builds.contains(where: { $0.sha256 == asset.hash }) {
                                        Label(asset.name + " in library", systemImage: "checkmark.circle").foregroundStyle(Color.fresh)
                                    } else {
                                        Button("Import " + asset.name) { model.download(asset, of: release, game: game) }
                                            .buttonStyle(ActionStyle(primary: true, compact: true))
                                    }
                                }
                                if let body = release.body { Text(body).textSelection(.enabled).foregroundStyle(Color.muted) }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding().background(Color.raised, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
            }
            .disabled(model.checking.contains(repo))
        }
    }
}
