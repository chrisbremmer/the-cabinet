import SwiftUI
import CabinetCore
import Hardware

struct Detail: View {
    @Environment(Library.self) private var model
    let game: Game
    @State private var developer = false
    var build: Build? { model.selection(game)?.build }
    var shots: [URL] { game.screenshots + model.captures(game) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Button { model.detail = nil } label: {
                    Label(model.shelf.name, systemImage: "chevron.left").fontWeight(.semibold)
                }.keyboardShortcut("[", modifiers: .command)
                Spacer()
                Button { model.toggleFavorite(game) } label: {
                    Glyph(model.prefs.favorites.contains(game.id) ? "heart.fill" : "heart", "Toggle favorite")
                        .foregroundStyle(Color.honey)
                }
                Menu { GameMenu(game: game) } label: { Glyph("ellipsis.circle", "More actions") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.padding(.horizontal, 32).padding(.vertical, 20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 25) {
                    if let hero = game.hero {
                        Artwork(url: hero, title: game.title).frame(height: 180).clipShape(RoundedRectangle(cornerRadius: 14))
                            .accessibilityLabel("Promotional artwork")
                    }
                    HStack(alignment: .center, spacing: 30) {
                        Artwork(url: model.cover(game), title: game.title)
                            .frame(width: 210, height: 315)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .shadow(color: .black.opacity(0.4), radius: 13, y: 7)
                            .help("Promotional artwork")
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Status(game: game)
                                Text("·").foregroundStyle(Color.muted)
                                Eyebrow(game.platform)
                                Eyebrow(game.category)
                            }
                            Text(game.title).font(.display(39)).tracking(-1).lineLimit(2).minimumScaleFactor(0.7)
                            if !game.description.isEmpty {
                                Text(game.description).font(.system(size: 15)).lineSpacing(4).foregroundStyle(Color.ink.opacity(0.83))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            versions
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 10) { actions }
                                VStack(alignment: .leading, spacing: 9) { actions }
                            }.disabled(build == nil)
                            if build != nil { ConnectionHint(device: model.usb) }
                            if let latest = model.availableRelease(game) {
                                Button("Available on GitHub · " + latest) { model.panel = .releases(game) }
                                    .foregroundStyle(Color.honey)
                            }
                            if game.project != nil && !game.available {
                                Text(build != nil ? "Project unavailable · Local copy playable offline" :
                                     game.builds.isEmpty ? "Project unavailable · No valid local build" :
                                     "Project unavailable · Select a local version").foregroundStyle(Color.muted)
                            }
                            if let date = model.prefs.played[game.id] {
                                Text("Last played here " + date.formatted(.relative(presentation: .named))).foregroundStyle(Color.muted)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Divider()
                    HStack(spacing: 20) {
                        tab("How to play", active: !developer) { developer = false }
                        tab("Builds & project", active: developer) { developer = true }
                        Spacer()
                        if let changelog = game.changelog {
                            Button("Release notes") { read(changelog) }.foregroundStyle(Color.honey)
                        }
                    }
                    if developer { project } else { guide }
                }.padding(32).frame(maxWidth: 1050, alignment: .leading)
            }
        }
    }

    func tab(_ text: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.display(18)).foregroundStyle(active ? Color.ink : .muted)
                .padding(.bottom, 7)
                .overlay(alignment: .bottom) { if active { Capsule().fill(Color.honey).frame(height: 3) } }
        }
    }

    @ViewBuilder var actions: some View {
        Button { model.play(game) } label: {
            Label("Play in emulator", systemImage: "play.fill").fixedSize()
        }.buttonStyle(ActionStyle(primary: true))
        Button { model.flash(game) } label: {
            Label("Flash to Chromatic", systemImage: "bolt.fill").fixedSize()
        }.buttonStyle(ActionStyle())
    }

    @ViewBuilder var versions: some View {
        if game.builds.isEmpty {
            Text("Waiting for a valid build").foregroundStyle(Color.honey)
        } else {
            HStack(spacing: 9) {
                Menu {
                    ForEach(game.builds) { item in
                        Button(item.label + " · " + item.channel + " · " + item.sha256.prefix(8)) { model.choose(item, game) }
                    }
                    Divider()
                    Button("Add local build…") { model.picker(game: game) }
                } label: {
                    HStack(spacing: 6) {
                        Text(build?.label ?? "Select version").lineLimit(1).fontWeight(.semibold)
                        Image(systemName: "chevron.down").font(.caption)
                    }.foregroundStyle(Color.honey)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Select version")
                if let build {
                    Text(build.channel.capitalized + "  ·  " + build.sizeLabel).foregroundStyle(Color.muted)
                    if game.builds.count > 1 { Text(build.sha256.prefix(8)).font(.micro).foregroundStyle(Color.muted) }
                    Button {
                        model.prefs.pinned[game.id] = model.prefs.pinned[game.id] == build.id ? nil : build.id
                    } label: { Glyph(model.prefs.pinned[game.id] == build.id ? "pin.fill" : "pin", "Pin or unpin this version at launch") }
                }
            }
        }
    }

    @ViewBuilder var guide: some View {
        let shots = self.shots
        if !game.instructions.isNilOrEmpty { Text(game.instructions ?? "").font(.system(size: 14)).lineSpacing(4) }
        if !game.controls.isEmpty {
            Text("Default keys    ↑ ↓ ← →   Move      Z   A      X   B      Return   Start      Space   Select")
                .font(.micro).foregroundStyle(Color.honey)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 295), spacing: 22, alignment: .leading)], alignment: .leading, spacing: 10) {
                ForEach(Array(game.controls.enumerated()), id: \.offset) { _, line in
                    let parts = line.components(separatedBy: "   ")
                    if parts.count == 2 {
                        HStack {
                            Text(parts[0]).font(.micro).foregroundStyle(Color.ink).padding(.horizontal, 8)
                                .padding(.vertical, 5).background(Color.raised, in: RoundedRectangle(cornerRadius: 5))
                            Text(parts[1]).foregroundStyle(Color.muted)
                        }
                    } else { Text(line) }
                }
            }
        }
        if game.controls.isEmpty && game.instructions.isNilOrEmpty {
            Text("Default emulator controls are arrows to move, Z for A, X for B, Return for Start and Space for Select. Remap them in the player.").foregroundStyle(Color.muted)
        }
        if !shots.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Eyebrow("Game captures")
                    Spacer()
                    Button("View screenshots") { model.panel = .gallery(shots, 0) }.foregroundStyle(Color.honey)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(Array(shots.enumerated()), id: \.offset) { index, url in
                            Button { model.panel = .gallery(shots, index) } label: {
                                Artwork(url: url, title: "Game capture", fit: true, pixel: true)
                                    .frame(width: 200, height: 160).clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay { if url.pathExtension.lowercased() == "gif" { Image(systemName: "play.circle.fill").font(.largeTitle).shadow(radius: 3) } }
                            }.accessibilityLabel("View capture \(index + 1)")
                        }
                    }
                }
            }
        }
        if !game.tags.isEmpty { Text(game.tags.joined(separator: "  ·  ")).foregroundStyle(Color.muted) }
    }

    @ViewBuilder var project: some View {
        HStack {
            Button("Add build…") { model.picker(game: game) }
            if let folder = game.project, game.available {
                Button("Open project") { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: folder.path) }
            }
            if let repo = game.repository, let url = URL(string: repo), url.scheme == "https", url.host == "github.com" {
                Button("GitHub") { NSWorkspace.shared.open(url) }
                Button("Releases…") { model.panel = .releases(game) }
            }
        }.buttonStyle(ActionStyle(compact: true))
        if let folder = game.project {
            Text((game.available ? "" : "Offline copy · ") + folder.path).textSelection(.enabled).foregroundStyle(Color.muted)
        }
        if !game.documents.isEmpty {
            HStack {
                Menu("Development documents") {
                    ForEach(game.documents, id: \.self) { url in
                        Button(url.lastPathComponent) { read(url) }
                    }
                }.fixedSize()
                Spacer()
                Text("Updated " + game.updated.formatted()).foregroundStyle(Color.muted)
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            ForEach(game.builds) { item in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(item.label).font(.display(17))
                        Text(item.channel.capitalized).foregroundStyle(Color.muted)
                        Spacer()
                        if item.sha256 == build?.sha256 {
                            Label("Selected", systemImage: "checkmark.circle.fill").foregroundStyle(Color.fresh)
                        } else {
                            Button("Select") { model.choose(item, game) }.foregroundStyle(Color.honey)
                        }
                        Button("Reveal ROM") { NSWorkspace.shared.activateFileViewerSelecting([item.rom]) }
                    }
                    Text("\(item.sizeLabel)  ·  \(item.mapper)  ·  File dated \(item.date.formatted())  ·  Validated at import")
                    Text("SHA-256   " + item.sha256).font(.micro).textSelection(.enabled)
                    if let commit = item.commit { Text("Source   " + commit).font(.micro).textSelection(.enabled) }
                    if let tests = item.tests { Text("Project report — " + tests).foregroundStyle(Color.muted) }
                    if let save = item.saveCompatibility { Text("Declared save format — " + save).foregroundStyle(Color.muted) }
                }.padding(16).background(Color.raised, in: RoundedRectangle(cornerRadius: 11))
            }
        }
    }

    func read(_ url: URL) {
        do { model.panel = .notes(url.lastPathComponent, try String(contentsOf: url, encoding: .utf8)) }
        catch { model.error = error.localizedDescription }
    }
}

private struct ConnectionHint: View {
    @ObservedObject var device: Chromatic
    var body: some View {
        Text(device.connected ? device.statusLabel + " · Review the target and save loss before writing." :
                device.statusLabel == "No Chromatic" ? "Connect by USB to flash. Local play is available offline." :
                device.statusLabel + " · Open Chromatic for details.")
            .font(.system(size: 12)).foregroundStyle(Color.muted)
    }
}

private extension Optional where Wrapped == String {
    var isNilOrEmpty: Bool { self?.isEmpty != false }
}
