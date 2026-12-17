import SwiftUI
import CabinetCore

struct Browse: View {
    @Environment(Library.self) var model
    @FocusState private var searching: Bool
    @State private var showFilters = false
    var body: some View {
        @Bindable var library = model
        let games = model.visible
        VStack(spacing: 0) {
            HStack(spacing: 15) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
                    TextField("Search games, genres, tags", text: $library.query)
                        .textFieldStyle(.plain).focused($searching)
                    if !model.query.isEmpty {
                        Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    } else {
                        Text("⌘ F").font(.system(size: 11, weight: .medium)).foregroundStyle(Color.muted)
                    }
                }.padding(.horizontal, 12).frame(width: 273, height: 35)
                    .background(Color.raised, in: RoundedRectangle(cornerRadius: 9))
                    .background(Button("Search") { searching = true }.keyboardShortcut("f").hidden())
                Spacer()
                Button { model.refresh() } label: { Glyph("arrow.clockwise", "Refresh library") }
                    .foregroundStyle(Color.muted).disabled(model.scanning)
                Menu {
                    Button("Import ROM…") { model.picker() }
                    Button("Watch folder…") { model.picker(folder: true) }
                } label: {
                    Label("Add games", systemImage: "plus").font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14).frame(height: 35)
                        .background(Color.raised, in: RoundedRectangle(cornerRadius: 9))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.padding(.horizontal, 32).padding(.vertical, 17)
            Divider()
            HStack(alignment: .center, spacing: 12) {
                Text(model.shelf.name).font(.display(31)).tracking(-0.6).lineLimit(1)
                Text("\(games.count)").font(.display(15)).foregroundStyle(Color.muted)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(Color.raised, in: Capsule())
                Spacer()
                if model.shelf != .recent && model.shelf != .updating {
                    Menu {
                        Picker("Sort by", selection: $library.prefs.order) {
                            ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "arrow.up.arrow.down")
                            Text(model.order.rawValue).fontWeight(.medium)
                            Image(systemName: "chevron.down").font(.caption2)
                        }.foregroundStyle(Color.muted)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
                Button { showFilters.toggle() } label: {
                    Glyph("line.3.horizontal.decrease.circle", "Filter games")
                        .foregroundStyle((model.genre != nil || model.playableOnly) ? Color.honey : Color.muted)
                }.popover(isPresented: $showFilters) {
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle("Playable builds only", isOn: $library.playableOnly)
                        Picker("Genre", selection: $library.genre) {
                            Text("All").tag(nil as String?)
                            ForEach(Set(model.catalog.games.flatMap(\.genre)).sorted(), id: \.self) { Text($0).tag(Optional($0)) }
                        }
                    }.padding().frame(width: 235)
                }
                HStack(spacing: 2) {
                    mode(false, "square.grid.2x2.fill")
                    mode(true, "list.bullet")
                }.padding(3).background(Color.rail, in: RoundedRectangle(cornerRadius: 9))
            }.padding(.horizontal, 32).padding(.top, 30).padding(.bottom, 21)
            if !model.ready {
                Spacer(); ProgressView(); Spacer()
            } else if games.isEmpty {
                empty
            } else {
                GeometryReader { geo in
                    let usable = geo.size.width - 44
                    let columns = max(1, Int(usable / (model.prefs.width + 20)))
                    // Let a short first shelf fill the window without stretching a lone cover.
                    let count = min(columns, max(games.count, Int(ceil(usable / (model.prefs.width * 1.62 + 20)))))
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20),
                                                 count: model.prefs.list ? 1 : count),
                                  alignment: .leading, spacing: model.prefs.list ? 8 : 30) {
                            ForEach(games) { game in
                                GameCard(game: game, list: model.prefs.list)
                            }
                        }.padding(.horizontal, 32).padding(.top, 6).padding(.bottom, 32)
                    }.id(model.shelf)
                }
            }
            Divider()
            HStack(spacing: 9) {
                Text("\(games.count) \(games.count == 1 ? "game" : "games")")
                Text("·")
                Text("\(games.filter { !$0.builds.isEmpty }.count) playable")
                if model.genre != nil || model.playableOnly {
                    Button("Clear filters") { model.genre = nil; model.playableOnly = false }.foregroundStyle(Color.honey)
                }
                Spacer()
                if !model.prefs.list {
                    Image(systemName: "square").font(.system(size: 9))
                    Slider(value: $library.prefs.width, in: 138...310, step: 8)
                        .controlSize(.small).frame(width: 97).accessibilityLabel("Cover size")
                    Image(systemName: "square").font(.system(size: 14))
                }
            }.foregroundStyle(Color.muted).font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 32).frame(height: 49)
        }
    }

    func mode(_ list: Bool, _ symbol: String) -> some View {
        let active = model.prefs.list == list
        return Button { model.prefs.list = list } label: {
            Glyph(symbol, list ? "List view" : "Grid view").frame(width: 33)
                .foregroundStyle(active ? Color.honey : Color.muted)
                .background(active ? Color.raised : .clear, in: RoundedRectangle(cornerRadius: 7))
        }
    }

    var empty: some View {
        VStack(spacing: 16) {
            Spacer()
            Mark()
            if model.catalog.games.isEmpty {
                Text("Start your collection").font(.display(24))
                Text("Drop a homebrew ROM or a game folder here.\nThe Cabinet also watches your Projects folder.")
                    .multilineTextAlignment(.center).foregroundStyle(Color.muted)
                Button("Watch a folder") { model.picker(folder: true) }.buttonStyle(ActionStyle(primary: true))
            } else {
                Text("No games here yet").font(.display(24))
                Text(hint).foregroundStyle(Color.muted)
                Button("Show all games") { model.open(.all) }.buttonStyle(ActionStyle())
            }
            Spacer()
        }.frame(maxWidth: .infinity)
    }

    var hint: String {
        if !model.query.isEmpty || model.playableOnly || model.genre != nil { return "Try another search or clear your filters." }
        switch model.shelf {
        case .favorites: return "Click the heart on a game to keep it here."
        case .recent: return "Games you play in the emulator will appear here."
        case .collection: return "Use the menu on a game to add it to this collection."
        default: return "Your other games are still in the library."
        }
    }
}

struct GameMenu: View {
    @Environment(Library.self) var model
    let game: Game
    var body: some View {
        Button("Game details") { model.detail = game.id }
        Button("Play in emulator") { model.play(game) }.disabled(model.selection(game) == nil)
        Button("Flash to Chromatic…") { model.flash(game) }.disabled(model.selection(game) == nil)
        Divider()
        Button(model.prefs.favorites.contains(game.id) ? "Remove from favorites" : "Add to favorites") { model.toggleFavorite(game) }
        if !model.prefs.hidden.contains(game.id) {
            if model.prefs.ranking?.contains(game.id) == true {
                Button("Remove from my ranking") { model.unrank(game) }
            } else {
                Button("Add to my ranking") { model.rank(game) }
            }
        }
        Menu("Collections") {
            ForEach(model.prefs.collections.keys.sorted(), id: \.self) { name in
                Toggle(name, isOn: Binding(get: { model.prefs.collections[name]?.contains(game.id) == true },
                                           set: { _ in model.prefs.collections[name]?.toggle(game.id) }))
            }
            Button("New collection…") { model.panel = .collection(game.id) }
        }
        Button(model.prefs.hidden.contains(game.id) ? "Unhide game" : "Hide game") { model.toggleHidden(game) }
    }
}

struct GameCard: View {
    @Environment(Library.self) var model
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var over = false
    let game: Game
    let list: Bool
    var build: Build? { model.selection(game)?.build }
    var favorite: Bool { model.prefs.favorites.contains(game.id) }
    var body: some View {
        Group {
            if list {
                HStack(spacing: 16) {
                    Button { model.detail = game.id } label: {
                        HStack(spacing: 16) {
                            cover.frame(width: 46, height: 69)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(game.title).font(.display(17)).lineLimit(1)
                                Text(game.category + "  ·  " + (build?.label ?? "No build")).foregroundStyle(Color.muted).lineLimit(1)
                            }
                            Spacer()
                            Status(game: game)
                            Text(game.updated, format: .dateTime.month(.abbreviated).day().year())
                                .foregroundStyle(Color.muted).frame(width: 106).help("Last library update")
                        }.contentShape(Rectangle())
                    }
                    heart
                    play
                    more
                }.padding(10).background(over ? Color.raised : .white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Button { model.detail = game.id } label: {
                        cover.aspectRatio(2.0/3, contentMode: .fit)
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(over ? Color.honey : Color.hair, lineWidth: over ? 2 : 1))
                            .shadow(color: .black.opacity(0.32), radius: 9, y: 6)
                            .offset(y: over && !reduce ? -3 : 0)
                    }.overlay(alignment: .bottomTrailing) {
                        if over && build != nil { play.padding(12) }
                    }
                    HStack(spacing: 3) {
                        Button(game.title) { model.detail = game.id }.font(.display(17)).lineLimit(1)
                        Spacer(minLength: 0)
                        heart
                        more
                    }.padding(.top, 10)
                    Text(game.category + "  ·  " + (build?.label ?? (game.builds.isEmpty ? "No build yet" : "Choose build")))
                        .font(.system(size: 13)).foregroundStyle(Color.muted).lineLimit(1)
                    Status(game: game).padding(.top, 9)
                }
            }
        }
        .onHover { state in withAnimation(reduce ? nil : .easeOut(duration: 0.12)) { over = state } }
        .contextMenu { GameMenu(game: game) }
        .help(game.description + "\nUpdated " + game.updated.formatted(date: .abbreviated, time: .omitted))
    }
    var cover: some View {
        Artwork(url: model.cover(game), title: game.title)
            .clipShape(RoundedRectangle(cornerRadius: list ? 5 : 11))
            .accessibilityLabel("Open " + game.title)
    }
    var play: some View {
        Button { model.play(game) } label: {
            Image(systemName: "play.fill").frame(width: 36, height: 36).background(Color.honey, in: Circle())
                .foregroundStyle(Color.rail).shadow(radius: 4)
        }.disabled(build == nil).opacity(build == nil ? 0.3 : 1).help("Play in emulator")
            .accessibilityLabel("Play " + game.title)
    }
    var heart: some View {
        Button { model.toggleFavorite(game) } label: {
            Image(systemName: favorite ? "heart.fill" : "heart").frame(width: 23, height: 28)
                .foregroundStyle(favorite ? Color.honey : Color.muted).contentShape(Rectangle())
        }.help(favorite ? "Unfavorite" : "Favorite").accessibilityLabel(favorite ? "Unfavorite" : "Favorite")
    }
    var more: some View {
        Menu { GameMenu(game: game) } label: {
            Image(systemName: "ellipsis").frame(width: 22, height: 28).foregroundStyle(Color.muted)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More actions")
    }
}
