import SwiftUI
import CabinetCore

struct SheetBody<Content: View>: View {
    @Environment(\.dismiss) var dismiss
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title).font(.display(23))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            content
            Spacer(minLength: 0)
        }.padding(26).frame(width: 600, height: 510).background(Color.surface)
    }
}

struct SettingsSheet: View {
    @Environment(Library.self) var model
    var body: some View {
        SheetBody("Library settings") {
            Text("Watch a game folder or a folder containing game projects. Removing a folder keeps imported builds, favorites and saves.")
                .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    ForEach(model.prefs.roots, id: \.self) { root in
                        HStack {
                            Label(root.path, systemImage: "folder")
                                .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                            Spacer()
                            Button("Stop watching") {
                                model.prefs.roots.removeAll { $0 == root }
                                model.watch()
                            }
                        }
                    }
                    HStack {
                        Button("Add folder…") { model.picker(folder: true) }
                        Button("Show local library") { NSWorkspace.shared.open(model.root) }
                    }
                    Divider()
                    Label("Library health", systemImage: model.catalog.issues.isEmpty ? "checkmark.seal" : "exclamationmark.triangle")
                        .font(.headline)
                    if model.catalog.issues.isEmpty {
                        Text("No import issues reported.").foregroundStyle(Color.fresh)
                    }
                    ForEach(Array(model.catalog.issues.enumerated()), id: \.offset) { _, issue in
                        Text(issue).textSelection(.enabled).foregroundStyle(Color.honey)
                    }
                    Divider()
                    Eyebrow("Privacy")
                    Text("Your library and emulator saves stay on this Mac. GitHub checks are optional per game. A USB connection never starts a write.").foregroundStyle(Color.muted)
                    if let license = Bundle.main.url(forResource: "binjgb-LICENSE", withExtension: "txt") {
                        Button("binjgb license") { NSWorkspace.shared.open(license) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct CollectionSheet: View {
    @Environment(Library.self) var model
    @State private var value = ""
    let game: String?
    var name: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("New collection").font(.display(22))
            TextField("Collection name", text: $value)
            HStack {
                Spacer()
                Button("Cancel") { model.panel = nil }.keyboardShortcut(.cancelAction)
                Button("Create") {
                    model.prefs.collections[name] = Set([game].compactMap { $0 })
                    model.panel = nil
                    if game == nil { model.open(.collection(name)) }
                }.disabled(name.isEmpty || name.count > 44 || model.prefs.collections[name] != nil)
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 360)
    }
}

struct Gallery: View {
    @Environment(\.dismiss) var dismiss
    let urls: [URL]
    @State var index: Int
    var body: some View {
        VStack(spacing: 15) {
            HStack {
                Text("Game captures").font(.display(20))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            let url = urls[index]
            if url.pathExtension.lowercased() == "gif" {
                MovieCapture(url: url).id(url)
            } else {
                Artwork(url: url, title: url.lastPathComponent, fit: true, pixel: true)
            }
            HStack {
                Button { index -= 1 } label: { Image(systemName: "chevron.left") }
                    .keyboardShortcut(.leftArrow, modifiers: []).disabled(index == 0)
                Text("\(index+1) of \(urls.count)").monospacedDigit()
                Button { index += 1 } label: { Image(systemName: "chevron.right") }
                    .keyboardShortcut(.rightArrow, modifiers: []).disabled(index + 1 >= urls.count)
                Spacer()
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
        }.padding(24).frame(width: 790, height: 617).background(Color.surface)
    }
}

private struct MovieCapture: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.image = NSImage(contentsOf: url)
        view.animates = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }
    func updateNSView(_ nsView: NSImageView, context: Context) {}
}
