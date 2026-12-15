import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let apkg = UTType(importedAs: "net.ankiweb.apkg", conformingTo: .zip)
    static let colpkg = UTType(importedAs: "net.ankiweb.colpkg", conformingTo: .zip)
}

struct DeckListView: View {
    @Environment(AppModel.self) private var app
    @State private var path: [Int64] = []
    @State private var addingNote = false
    @State private var newDeckName = ""
    @State private var showNewDeck = false
    @State private var renaming: Deck?
    @State private var renameText = ""
    @State private var deleting: Deck?
    @State private var studying: StudyTarget?
    @State private var creatingFiltered = false

    struct StudyTarget: Identifiable { let id: Int64 }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if app.deckTree.isEmpty {
                    ContentUnavailableView {
                        Label("No Decks", systemImage: "rectangle.stack")
                    } description: {
                        Text("Sync with AnkiWeb, import a deck, or add a note to get started.")
                    } actions: {
                        Button("Import a Deck", systemImage: "square.and.arrow.down") { app.showFilePicker = true }
                            .buttonStyle(.glassProminent)
                        Link(destination: URL(string: "https://ankiweb.net/shared/decks")!) {
                            Label("Browse Shared Decks", systemImage: "safari")
                        }
                        .buttonStyle(.glass)
                    }
                } else {
                    Section {
                        TodaySummary(tree: app.deckTree)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                    Section {
                        ForEach(app.deckTree) { node in
                            DeckRow(node: node, depth: 0, onStudy: { studying = StudyTarget(id: $0) },
                                    onOpen: { path.append($0) }, onRename: startRename, onDelete: { deleting = $0 })
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Decks")
            .navigationSubtitle(app.profiles.count > 1 ? app.profile.name : "")
            .navigationDestination(for: Int64.self) { id in
                DeckOverviewView(deckID: id) { studying = StudyTarget(id: id) }
            }
            .refreshable { await app.sync() }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: { ["apkg", "colpkg"].contains($0.pathExtension.lowercased()) }) else {
                    return false
                }
                app.beginImport(url)
                return true
            }
            .onChange(of: app.studyRequest) { _, id in
                guard let id else { return }
                app.studyRequest = nil
                // let the import sheet finish dismissing before presenting
                Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    studying = StudyTarget(id: id)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SyncButton()
                }
                if app.profiles.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        ProfileMenu()
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button("Add Note", systemImage: "square.and.pencil") { addingNote = true }
                        Button("New Deck", systemImage: "folder.badge.plus") {
                            newDeckName = ""
                            showNewDeck = true
                        }
                        Button("Create Filtered Deck", systemImage: "line.3.horizontal.decrease.circle") { creatingFiltered = true }
                        Button("Import Deck", systemImage: "square.and.arrow.down") { app.showFilePicker = true }
                        Link(destination: URL(string: "https://ankiweb.net/shared/decks")!) {
                            Label("Get Shared Decks", systemImage: "safari")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add")
                }
            }
            .sheet(isPresented: $addingNote) {
                NavigationStack { NoteEditorView(mode: .add(deckID: nil)) }
            }
            .sheet(isPresented: $creatingFiltered) {
                NavigationStack {
                    FilteredDeckEditor(deckID: nil) { id in
                        Task {
                            try? await Task.sleep(for: .milliseconds(600))
                            studying = StudyTarget(id: id)
                        }
                    }
                }
            }
            .fullScreenCover(item: $studying) { target in
                StudyView(app: app, deckID: target.id)
            }
            .alert("New Deck", isPresented: $showNewDeck) {
                TextField("Name", text: $newDeckName)
                Button("Create") { app.perform { _ = try $0.addDeck(named: newDeckName) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Use :: to make a subdeck, e.g. Languages::Spanish.")
            }
            .alert("Rename Deck", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $renameText)
                Button("Rename") {
                    if let deck = renaming { app.perform { try $0.renameDeck(deck.id, to: renameText) } }
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Delete “\(deleting?.name ?? "")”?",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible)
            {
                Button("Delete Deck and Cards", role: .destructive) {
                    if let deck = deleting { app.perform { try $0.removeDeck(deck.id) } }
                }
            } message: {
                Text("All cards in this deck and its subdecks will be deleted.")
            }
        }
    }

    private func startRename(_ deck: Deck) {
        renameText = deck.name
        renaming = deck
    }
}

struct SyncButton: View {
    @Environment(AppModel.self) private var app
    @State private var showLogin = false

    var body: some View {
        Button {
            if app.isLoggedIn {
                Task { await app.sync() }
            } else {
                showLogin = true
            }
        } label: {
            if app.isSyncing {
                ProgressView()
            } else {
                Image(systemName: app.hasUnsyncedChanges ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(app.hasUnsyncedChanges ? Color.accentColor : Color.primary)
            }
        }
        .disabled(app.isSyncing)
        .accessibilityLabel("Sync")
        .accessibilityValue(app.isSyncing ? "Syncing" : (app.hasUnsyncedChanges ? "Unsynced changes" : ""))
        .sheet(isPresented: $showLogin) {
            NavigationStack { LoginView() }
        }
    }
}

struct TodaySummary: View {
    let tree: [DeckTreeNode]

    var body: some View {
        let total = tree.reduce(DeckCounts()) { acc, n in
            DeckCounts(new: acc.new + n.counts.new, learn: acc.learn + n.counts.learn, review: acc.review + n.counts.review)
        }
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                stat("New", total.new, .blue)
                stat("Learn", total.learn, .red)
                stat("Review", total.review, .green)
            }
        }
        .padding(.vertical, 4)
    }

    private func stat(_ title: String, _ value: Int, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(color)
                .contentTransition(.numericText())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .glassEffect(.regular.tint(color.opacity(0.08)), in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(title)")
    }
}

struct DeckRow: View {
    @Environment(AppModel.self) private var app
    let node: DeckTreeNode
    let depth: Int
    let onStudy: (Int64) -> Void
    let onOpen: (Int64) -> Void
    let onRename: (Deck) -> Void
    let onDelete: (Deck) -> Void
    @State private var expanded: Bool?

    private var isExpanded: Bool { expanded ?? !node.deck.collapsed }

    /// Card and suspended totals for this deck and its subdecks.
    private var suspension: SuspensionCounts { Self.suspension(of: node, in: app.deckSuspension) }

    private static func suspension(of node: DeckTreeNode, in map: [Int64: SuspensionCounts]) -> SuspensionCounts {
        node.children.reduce(map[node.id] ?? SuspensionCounts()) { $0 + suspension(of: $1, in: map) }
    }

    private func setSuspended(_ suspend: Bool) {
        let id = node.deck.id
        app.perform { try $0.suspendDeck(id, suspend) }
    }

    var body: some View {
        Group {
            HStack(spacing: 10) {
                if !node.children.isEmpty {
                    Button {
                        withAnimation(.snappy) { toggle() }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isExpanded ? "Collapse \(node.deck.baseName)" : "Expand \(node.deck.baseName)")
                    .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                } else {
                    Color.clear.frame(width: 20, height: 28)
                }
                Text(node.deck.baseName)
                    .font(depth == 0 ? .body.weight(.medium) : .body)
                    .foregroundStyle(node.deck.isFiltered ? Color.accentColor
                                     : (suspension.allSuspended ? Color.secondary : Color.primary))
                    .lineLimit(2)
                if suspension.allSuspended {
                    Image(systemName: "pause.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.yellow)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 8)
                CountsView(counts: node.counts)
            }
            .padding(.leading, CGFloat(depth) * 16)
            .contentShape(.rect)
            .onTapGesture { onStudy(node.deck.id) }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(node.deck.baseName)
            .accessibilityValue(suspension.allSuspended ? "Suspended, " + countsDescription(node.counts)
                                : countsDescription(node.counts))
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Starts studying this deck")
            .accessibilityAction { onStudy(node.deck.id) }
            .accessibilityActions {
                if !node.children.isEmpty {
                    Button(isExpanded ? "Collapse" : "Expand") { withAnimation(.snappy) { toggle() } }
                }
                Button("Overview & Options") { onOpen(node.deck.id) }
                Button("Rename") { onRename(node.deck) }
                if !node.deck.isFiltered {
                    let s = suspension
                    if s.suspended < s.total { Button("Suspend All Cards") { setSuspended(true) } }
                    if s.suspended > 0 { Button("Unsuspend All Cards") { setSuspended(false) } }
                }
                if node.deck.id != 1 {
                    Button("Delete") { onDelete(node.deck) }
                }
            }
            .contextMenu {
                Button("Study", systemImage: "play.fill") { onStudy(node.deck.id) }
                Button("Overview & Options", systemImage: "info.circle") { onOpen(node.deck.id) }
                Button("Rename", systemImage: "pencil") { onRename(node.deck) }
                if !node.deck.isFiltered {
                    let s = suspension
                    if s.suspended < s.total {
                        Button("Suspend All Cards", systemImage: "pause.circle") { setSuspended(true) }
                    }
                    if s.suspended > 0 {
                        Button("Unsuspend All Cards", systemImage: "play.circle") { setSuspended(false) }
                    }
                }
                if node.deck.id != 1 {
                    Button("Delete", systemImage: "trash", role: .destructive) { onDelete(node.deck) }
                }
            }
            .swipeActions(edge: .trailing) {
                Button("Options", systemImage: "gearshape") { onOpen(node.deck.id) }
                    .tint(.gray)
            }

            if isExpanded {
                ForEach(node.children) { child in
                    DeckRow(node: child, depth: depth + 1, onStudy: onStudy, onOpen: onOpen,
                            onRename: onRename, onDelete: onDelete)
                }
            }
        }
    }

    private func toggle() {
        let newValue = !isExpanded
        expanded = newValue
        var deck = node.deck
        deck.json["collapsed"] = .bool(!newValue)
        // collapsing is a UI preference; like Anki, it is saved and synced
        app.perform { try $0.updateDeck(deck) }
    }
}

/// Spoken form of a deck's due counts, which are otherwise shown only as coloured numbers.
func countsDescription(_ c: DeckCounts) -> String {
    "\(c.new) new, \(c.learn) learning, \(c.review) to review"
}

struct CountsView: View {
    let counts: DeckCounts
    @AppStorage(ThemeKey.colorfulDeckCounts) private var colorful = true

    var body: some View {
        HStack(spacing: 10) {
            number(counts.new, .blue)
            number(counts.learn, .red)
            number(counts.review, .green)
        }
        .font(.subheadline.monospacedDigit().weight(.semibold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(countsDescription(counts))
    }

    private func number(_ n: Int, _ color: Color) -> some View {
        Text("\(n)")
            .foregroundStyle(n == 0 ? Color.secondary.opacity(0.4) : (colorful ? color : Color.primary))
            .frame(minWidth: 24, alignment: .trailing)
    }
}
