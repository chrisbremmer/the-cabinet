import SwiftUI
import Hardware
import Player
import CabinetCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var library: Library?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if library?.usb.inFlight == true {
            Task { @MainActor in
                while library?.usb.inFlight == true {
                    try? await Task.sleep(for: .milliseconds(200))
                }
                sender.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main struct CabinetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var session = LibrarySession(usbEnabled: !CommandLine.arguments.contains("--no-usb"))
    private var library: Library? { session.library }

    private func size(_ width: CGFloat, _ height: CGFloat) {
        guard let window = NSApp.mainWindow, !window.styleMask.contains(.fullScreen) else { return }
        window.setContentSize(NSSize(width: width, height: height))
        window.center()
    }
    var body: some Scene {
        Window("The Cabinet", id: "main") {
            if let library {
                CabinetWindow().environment(library)
                    .onAppear {
                        delegate.library = library
                        library.start()
                        NSApp.setActivationPolicy(.regular)
                        NSApp.activate(ignoringOtherApps: true)
                    }
            } else {
                ContentUnavailableView("Library unavailable", systemImage: "lock",
                                       description: Text(session.failure))
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1220, height: 790)
        .commands {
            CommandGroup(after: .sidebar) {
                Button("Standard Window Size") { size(1220, 790) }
                    .keyboardShortcut("1", modifiers: [.command, .option])
                    .disabled(library == nil || library?.panel != nil)
                Button("Compact Window Size") { size(940, 650) }
                    .keyboardShortcut("2", modifiers: [.command, .option])
                    .disabled(library == nil || library?.panel != nil)
            }
            CommandGroup(replacing: .newItem) {
                Button("Import ROM…") { library?.picker() }.keyboardShortcut("o")
                    .disabled(library == nil || library?.playing != nil || library?.panel != nil)
                Button("Watch Folder…") { library?.picker(folder: true) }.keyboardShortcut("o", modifiers: [.command, .shift])
                    .disabled(library == nil || library?.playing != nil || library?.panel != nil)
                Button("Refresh Library") { library?.refresh() }.keyboardShortcut("r").disabled(library == nil)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Library Settings…") { library?.panel = .settings }.keyboardShortcut(",")
                    .disabled(library == nil || library?.playing != nil || library?.panel != nil)
            }
        }
    }
}

struct CabinetWindow: View {
    @Environment(Library.self) private var model
    @State private var dropping = false
    var body: some View {
        @Bindable var library = model
        Group {
            if let playing = model.playing {
                GamePlayer(rom: playing.build.rom, sha256: playing.build.sha256, title: playing.game.title + " · " + playing.build.label,
                           saveRoot: model.saveRoot(playing), onClose: { model.playing = nil },
                           onStarted: { model.prefs.played[playing.game.id] = Date() })
                    .id(playing.id)
            } else {
                HStack(spacing: 0) {
                    Sidebar().frame(width: 215)
                    Rectangle().fill(Color.hair).frame(width: 1)
                    if let id = model.detail, let game = model.catalog.games.first(where: { $0.id == id }) {
                        Detail(game: game).id(id)
                    } else if model.shelf == .leaderboard {
                        Leaderboard()
                            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                                model.loadReviews()
                            }
                    } else {
                        Browse()
                    }
                }
                .overlay { if dropping { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.honey, lineWidth: 4) } }
                .dropDestination(for: URL.self) { urls, _ in
                    let files = urls.filter(\.isFileURL)
                    model.add(files)
                    return !files.isEmpty
                } isTargeted: { dropping = $0 }
            }
        }
        .buttonStyle(.plain).tint(Color.honey).foregroundStyle(Color.ink)
        .frame(minWidth: 940, minHeight: 650)
        .background(Color.surface.ignoresSafeArea()).preferredColorScheme(.dark)
        .sheet(item: $library.panel) { panel in
            Group {
                switch panel {
                case .usb(let item):
                    FlashPanel(device: model.usb, rom: item?.build.rom, sha256: item?.build.sha256,
                               title: item?.game.title ?? "Device connection",
                               version: item?.build.label ?? "Choose a game to review a write.")
                case .settings: SettingsSheet()
                case .collection(let game): CollectionSheet(game: game)
                case .gallery(let urls, let index): Gallery(urls: urls, index: index)
                case .notes(let name, let text):
                    SheetBody(name) {
                        ScrollView {
                            Text(text).font(.body).lineSpacing(4).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                case .releases(let game): ReleaseSheet(game: game)
                }
            }.environment(model).preferredColorScheme(.dark)
        }
        .alert("The Cabinet", isPresented: Binding(get: { model.error != nil && model.panel == nil },
            set: { if !$0 { model.error = nil } })) {
                Button("OK") { model.error = nil }
            } message: { Text(model.error ?? "") }
    }
}

struct Sidebar: View {
    @Environment(Library.self) var model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                Mark()
                Text("The Cabinet").font(.display(21)).tracking(-0.5)
            }.padding(.leading, 10).padding(.top, 21).padding(.bottom, 34)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow("Library").padding(.leading, 13).padding(.bottom, 7)
                    ForEach([Shelf.all, .favorites, .leaderboard, .recent, .updating, .development, .released, .hidden], id: \.self) { shelf in
                        entry(shelf)
                    }
                    HStack {
                        Eyebrow("Collections")
                        Spacer()
                        Button { model.panel = .collection(nil) } label: { Glyph("plus", "New collection") }
                    }.padding(.leading, 13).padding(.top, 22)
                    ForEach(model.prefs.collections.keys.sorted(), id: \.self) { name in
                        entry(.collection(name)).contextMenu {
                            Button("Remove collection", role: .destructive) {
                                if model.shelf == .collection(name) { model.open(.all) }
                                model.prefs.collections[name] = nil
                            }
                        }
                    }
                    if model.prefs.collections.isEmpty {
                        Button("New collection…") { model.panel = .collection(nil) }
                            .foregroundStyle(Color.muted).padding(.leading, 13).padding(.vertical, 4)
                    }
                }
            }.scrollIndicators(.hidden)
            Spacer(minLength: 12)
            DeviceBadge(device: model.usb)
            Button { model.panel = .settings } label: {
                HStack(spacing: 10) {
                    Image(systemName: "gearshape")
                    Text("Library settings")
                    Spacer()
                    if !model.catalog.issues.isEmpty { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.honey) }
                }.foregroundStyle(Color.muted).padding(12).contentShape(Rectangle())
            }.padding(.top, 5)
        }
        .padding(.horizontal, 13).padding(.bottom, 14).background(Color.rail.ignoresSafeArea())
    }

    func entry(_ shelf: Shelf) -> some View {
        let active = model.shelf == shelf
        return Button { model.open(shelf) } label: {
            HStack(spacing: 10) {
                Image(systemName: shelf.symbol).frame(width: 18)
                Text(shelf.name).lineLimit(1)
                Spacer(minLength: 0)
                if shelf != .recent && shelf != .updating && shelf != .leaderboard {
                    Text("\(model.games(on: shelf).count)").font(.system(size: 12, design: .rounded))
                        .foregroundStyle(active ? Color.honey : Color.muted)
                }
            }.font(.system(size: 13.5, weight: active ? .semibold : .medium))
                .padding(.horizontal, 12).frame(height: 37).contentShape(Rectangle())
                .foregroundStyle(active ? Color.honey : Color.ink.opacity(0.79))
                .background(active ? Color.honey.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        }.accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct DeviceBadge: View {
    @Environment(Library.self) private var model
    @ObservedObject var device: Chromatic
    var body: some View {
        Button { model.panel = .usb(nil) } label: {
            HStack(spacing: 10) {
                Image(systemName: "gamecontroller").font(.system(size: 21))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chromatic").font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 5) {
                        Circle().fill(device.connected ? Color.fresh : device.statusLabel == "No Chromatic" ? .muted : .honey)
                            .frame(width: 6, height: 6)
                        Text(device.statusLabel == "No Chromatic" ? "Disconnected" : device.statusLabel)
                            .font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.muted)
            }.padding(12).background(Color.raised.opacity(0.75), in: RoundedRectangle(cornerRadius: 11))
        }.help("Check USB connection or open save archive")
    }
}
