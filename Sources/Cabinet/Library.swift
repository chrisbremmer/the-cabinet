import SwiftUI
import CabinetCore
import Darwin
import Hardware
import UniformTypeIdentifiers

enum Shelf: Hashable {
    case all, favorites, leaderboard, recent, updating, development, released, hidden, collection(String)
    var name: String {
        switch self {
        case .all: return "All games"
        case .favorites: return "Favorites"
        case .leaderboard: return "Leaderboard"
        case .recent: return "Recently played"
        case .updating: return "Recently updated"
        case .development: return "In development"
        case .released: return "Released"
        case .hidden: return "Hidden"
        case .collection(let name): return name
        }
    }
    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .favorites: return "heart.fill"
        case .leaderboard: return "trophy.fill"
        case .recent: return "clock"
        case .updating: return "arrow.triangle.2.circlepath"
        case .development: return "hammer"
        case .released: return "checkmark.seal"
        case .hidden: return "eye.slash"
        case .collection: return "rectangle.stack"
        }
    }
}

enum Order: String, Codable, CaseIterable { case name = "Title", updated = "Last updated", played = "Last played" }
struct LibraryPreferences: Codable {
    var roots = [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Projects", isDirectory: true)]
    var ranking: [String]?
    var funReasons: [String: Set<String>]?
    var favorites = Set<String>()
    var hidden = Set<String>()
    var collections = [String: Set<String>]()
    var played = [String: Date]()
    var pinned = [String: String]()
    var list = false
    var width = 202.0
    var order = Order.name
    var releaseChecks = Set<String>()
}

struct Selection: Identifiable {
    let game: Game
    let build: Build
    var id: String { game.id + build.sha256 }
}

enum Panel: Identifiable {
    case usb(Selection?), settings, collection(String?), gallery([URL], Int), notes(String, String), releases(Game)
    var id: String {
        switch self {
        case .usb: return "usb"
        case .settings: return "settings"
        case .collection: return "collection"
        case .gallery: return "gallery"
        case .notes: return "notes"
        case .releases: return "releases"
        }
    }
}

@MainActor @Observable final class Library {
    nonisolated static let standard = URL.applicationSupportDirectory.appendingPathComponent("The Cabinet", isDirectory: true)
    let root: URL
    let store: LibraryStore
    let usb: Chromatic
    var catalog = LibrarySnapshot()
    var reviews = [String: [CouncilReview]]()
    var boardError: String?
    var shelf = Shelf.all
    var query = ""
    var genre: String?
    var playableOnly = false
    var detail: String?
    var playing: Selection?
    var panel: Panel?
    var error: String?
    var scanning = false
    var ready = false
    var selected = [String: String]()
    var releases = [String: [Release]]()
    var checking = Set<String>()
    var releaseError = [String: String]()
    var prefs: LibraryPreferences { didSet { persist() } }
    private var preferencesURL: URL { root.appendingPathComponent("preferences.json") }
    private var writable = true
    private var watcher: LibraryWatcher?
    private var pendingRefresh = false
    private var started = false

    init(root: URL = Library.standard, usbEnabled: Bool = true) {
        self.root = root
        store = LibraryStore(root: root)
        usb = Chromatic(vault: root.appendingPathComponent("ROMs"), enabled: usbEnabled)
        prefs = LibraryPreferences()
        if FileManager.default.fileExists(atPath: preferencesURL.path) {
            do { prefs = try JSONDecoder().decode(LibraryPreferences.self, from: Data(contentsOf: preferencesURL)) }
            catch {
                writable = false
                self.error = "Preferences could not be read. The original is preserved. Changes will last for this session only."
            }
        }
    }

    private func persist() {
        guard writable else { return }
        do { try JSONEncoder().encode(prefs).write(to: preferencesURL, options: .atomic) }
        catch { self.error = "Could not save preferences. " + error.localizedDescription }
    }

    func start() {
        guard !started else { return }
        started = true
        watch()
        usb.start()
    }

    func watch() {
        watcher = LibraryWatcher(roots: prefs.roots) { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        refresh()
    }

    func refresh() {
        if scanning { pendingRefresh = true; return }
        scanning = true
        Task {
            repeat {
                pendingRefresh = false
                do {
                    catalog = try await store.scan(roots: prefs.roots)
                    if !ready {
                        for game in catalog.games where enabled(game) { check(game) }
                    }
                } catch { self.error = error.localizedDescription }
                loadReviews()
                ready = true
            } while pendingRefresh
            scanning = false
        }
    }

    func open(_ shelf: Shelf) {
        if shelf == .leaderboard { loadReviews() }
        self.shelf = shelf
        query = ""
        genre = nil
        playableOnly = false
        detail = nil
    }

    func games(on shelf: Shelf) -> [Game] {
        catalog.games.filter { game in
            if prefs.hidden.contains(game.id) { return shelf == .hidden }
            switch shelf {
            case .all, .updating, .leaderboard: return true
            case .recent: return prefs.played[game.id] != nil
            case .favorites: return prefs.favorites.contains(game.id)
            case .development: return game.status == "development" && game.project != nil
            case .released: return game.status == "released"
            case .hidden: return false
            case .collection(let name): return prefs.collections[name]?.contains(game.id) ?? false
            }
        }
    }

    var order: Order { shelf == .recent ? .played : shelf == .updating ? .updated : prefs.order }
    var visible: [Game] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return games(on: shelf).filter { game in
            (!playableOnly || !game.builds.isEmpty) && (genre.map { game.genre.contains($0) } ?? true)
                && (search.isEmpty || ([game.title, game.description] + game.genre + game.tags)
                    .joined(separator: " ").localizedCaseInsensitiveContains(search))
        }.sorted {
            switch order {
            case .name: return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            case .updated: return $0.updated > $1.updated
            case .played: return (prefs.played[$0.id] ?? .distantPast) > (prefs.played[$1.id] ?? .distantPast)
            }
        }
    }

    func selection(_ game: Game) -> Selection? {
        let digest = selected[game.id] ?? prefs.pinned[game.id]
        let build = digest == nil ? game.builds.first : game.builds.first { $0.sha256 == digest }
        return build.map { Selection(game: game, build: $0) }
    }
    func choose(_ build: Build, _ game: Game) { selected[game.id] = build.sha256 }
    func toggleFavorite(_ game: Game) { prefs.favorites.toggle(game.id) }
    func toggleHidden(_ game: Game) { prefs.hidden.toggle(game.id); detail = nil }
    func play(_ game: Game) { playing = selection(game) }
    func flash(_ game: Game) {
        if let item = selection(game) { panel = .usb(item) }
    }

    func cover(_ game: Game) -> URL? {
        let override = root.appendingPathComponent("Covers/\(game.id).jpg")
        return FileManager.default.fileExists(atPath: override.path) ? override : game.cover
    }

    private func importRoot(_ digest: String) -> URL? {
        guard digest.utf8.count == 64, digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { return nil }
        return root.appendingPathComponent("Player/imported-" + digest, isDirectory: true)
    }

    /// A loose import can acquire a project ID while the emulator is running.
    /// Keep its history in place and prefer any existing named-game save, even a damaged one.
    func saveRoot(_ item: Selection) -> URL {
        let named = root.appendingPathComponent("Player/" + item.game.id, isDirectory: true)
        let digest = item.build.sha256
        guard let imported = importRoot(digest), named != imported else { return named }
        func hasHistory(_ folder: URL) -> Bool? {
            var remaining = 4096
            return visitPlayerFiles(folder.appendingPathComponent(digest), remaining: &remaining) { name, regular in
                guard name.hasSuffix(".sav") else { return false }
                return regular || folder == named
            }
        }
        return hasHistory(imported) == true && hasHistory(named) == false ? imported : named
    }

    func captures(_ game: Game) -> [URL] {
        let named = root.appendingPathComponent("Player/" + game.id, isDirectory: true)
        var captures = [String: URL]()
        var remaining = 4096
        func collect(_ folder: URL, digest: String? = nil) {
            let directory = folder.appendingPathComponent("Screenshots", isDirectory: true)
            _ = visitPlayerFiles(directory, remaining: &remaining) { name, regular in
                guard regular, name.hasSuffix(".png"), captures[name] == nil else { return false }
                if let digest, !name.hasPrefix(digest + "-") { return false }
                captures[name] = directory.appendingPathComponent(name, isDirectory: false)
                return false
            }
        }
        collect(named)
        for build in game.builds.prefix(256) where remaining > 0 {
            if let imported = importRoot(build.sha256), imported != named {
                collect(imported, digest: build.sha256)
            }
        }
        return captures.values.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// Only inspect direct children of the expected private folder. A nil result means
    /// access failed or the budget ran out, so never use that to infer a missing save.
    private func visitPlayerFiles(_ folder: URL, remaining: inout Int, _ match: (String, Bool) -> Bool) -> Bool? {
        let path = folder.path
        let local = path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
        let fd = Darwin.open(local, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { return errno == ENOENT ? false : nil }
        guard let directory = fdopendir(fd) else { close(fd); return nil }
        defer { closedir(directory) }
        while remaining > 0 {
            errno = 0
            guard let entry = readdir(directory) else { return errno == 0 ? false : nil }
            remaining -= 1
            let name = withUnsafeBytes(of: &entry.pointee.d_name) { bytes in
                String(decoding: bytes.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
            }
            guard !name.hasPrefix(".") else { continue }
            var info = stat()
            let regular = fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 && info.st_mode & S_IFMT == S_IFREG
            if match(name, regular) { return true }
        }
        return nil
    }

    func add(_ urls: [URL], game: Game? = nil) {
        Task {
            for url in urls where url.isFileURL {
                let file = url.standardizedFileURL
                if game == nil && (file.hasDirectoryPath || file.lastPathComponent == "cabinet.json") {
                    let folder = file.hasDirectoryPath ? file : file.deletingLastPathComponent()
                    guard folder.path != "/", folder.path != NSHomeDirectory() else {
                        error = "Choose a dedicated game folder."; continue
                    }
                    if !prefs.roots.contains(folder) { prefs.roots.append(folder) }
                    watch()
                } else {
                    do {
                        catalog = try await store.importROM(file, gameID: game?.id)
                        if let game {
                            let digest = try ROM.inspect(file).sha256
                            selected[game.id] = digest
                        }
                    } catch { self.error = error.localizedDescription }
                }
            }
        }
    }

    func picker(folder: Bool = false, game: Game? = nil) {
        let dialog = NSOpenPanel()
        dialog.canChooseFiles = !folder
        dialog.canChooseDirectories = folder
        dialog.allowsMultipleSelection = game == nil
        dialog.prompt = folder ? "Watch folder" : "Import ROM"
        if !folder { dialog.allowedContentTypes = ["gb", "gbc"].compactMap { UTType(filenameExtension: $0) } }
        if dialog.runModal() == .OK { add(dialog.urls, game: game) }
    }
}

extension Set where Element == String {
    mutating func toggle(_ id: String) { if !insert(id).inserted { remove(id) } }
}

extension Build {
    var label: String { version.first?.isNumber == true ? "v" + version : version }
    var sizeLabel: String { "\(size / 1024) KiB" }
}
