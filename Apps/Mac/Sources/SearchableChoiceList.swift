import SwiftUI

enum ChoiceSearch {
    /// Ranks matches: prefix (0), word starts (1), inside a word (2).
    static func filter<Item>(
        _ items: [Item],
        query: String,
        searchText: (Item) -> String
    ) -> [Item] {
        let words = words(in: query)
        guard let first = words.first else { return items }
        let ranked = items.enumerated().compactMap { offset, item -> (rank: Int, offset: Int, item: Item)? in
            let text = fold(searchText(item))
            guard words.allSatisfy(text.contains) else { return nil }
            let textWords = text.split { !$0.isLetter && !$0.isNumber }
            let startsWords = words.allSatisfy { word in textWords.contains { $0.hasPrefix(word) } }
            let rank = !startsWords ? 2 : text.hasPrefix(first) ? 0 : 1
            return (rank, offset, item)
        }
        return ranked.sorted { ($0.rank, $0.offset) < ($1.rank, $1.offset) }.map(\.item)
    }

    static func emphasising(_ query: String, in label: String) -> AttributedString {
        var emphasised = AttributedString(label)
        for word in words(in: query) {
            guard let match = label.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]),
                  let range = Range(match, in: emphasised)
            else { continue }
            emphasised[range].inlinePresentationIntent = .stronglyEmphasized
        }
        return emphasised
    }

    private static func words(in query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

/// Searchable, keyboard-driven list for a picker popover; `clearSelection` makes it multi-select.
struct SearchableChoiceList<Item: Identifiable>: View where Item.ID: Hashable {
    @Environment(\.uiScale) private var uiScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let items: [Item]
    private let selectedIDs: Set<Item.ID>
    private let searchPrompt: String
    private let emptyMessage: String
    private let label: (Item) -> String
    private let searchText: (Item) -> String
    private let detail: ((Item) -> String)?
    private let clearSelection: (() -> Void)?
    private let activate: (Item) -> Void
    private let dismiss: () -> Void

    @State private var query = ""
    @State private var highlightedID: Item.ID?
    @State private var keyboardMoves = 0
    @State private var pointer = PointerLocation()
    @FocusState private var isSearchFocused: Bool

    init(
        items: [Item],
        selectedIDs: Set<Item.ID>,
        searchPrompt: String,
        emptyMessage: String,
        label: @escaping (Item) -> String,
        searchText: @escaping (Item) -> String,
        detail: ((Item) -> String)? = nil,
        clearSelection: (() -> Void)? = nil,
        activate: @escaping (Item) -> Void,
        dismiss: @escaping () -> Void
    ) {
        self.items = items
        self.selectedIDs = selectedIDs
        self.searchPrompt = searchPrompt
        self.emptyMessage = emptyMessage
        self.label = label
        self.searchText = searchText
        self.detail = detail
        self.clearSelection = clearSelection
        self.activate = activate
        self.dismiss = dismiss
        _highlightedID = State(
            initialValue: items.first { selectedIDs.contains($0.id) }?.id ?? items.first?.id
        )
    }

    private var filteredItems: [Item] {
        ChoiceSearch.filter(items, query: query, searchText: searchText)
    }

    var body: some View {
        let filtered = filteredItems
        VStack(alignment: .leading, spacing: 8 * uiScale) {
            searchField

            if filtered.isEmpty {
                Text(items.isEmpty ? emptyMessage : "Nothing matches “\(query)”.")
                    .uiFont(.callout)
                    .foregroundStyle(GlassInk.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 48 * uiScale, alignment: .center)
            } else {
                ScrollViewReader { proxy in
                    SizedScrollView(maxHeight: 264 * uiScale) {
                        LazyVStack(spacing: 2 * uiScale) {
                            ForEach(filtered) { item in
                                row(item)
                                    .id(item.id)
                            }
                        }
                    }
                    .onAppear { proxy.scrollTo(highlightedID, anchor: .center) }
                    .onChange(of: keyboardMoves) {
                        if reduceMotion {
                            proxy.scrollTo(highlightedID)
                        } else {
                            withAnimation(.easeOut(duration: 0.14)) { proxy.scrollTo(highlightedID) }
                        }
                    }
                    .onChange(of: query) { proxy.scrollTo(highlightedID, anchor: .top) }
                }
            }

            if let clearSelection, !selectedIDs.isEmpty {
                Divider()
                HStack {
                    Text("\(selectedIDs.count.formatted()) selected")
                        .foregroundStyle(GlassInk.secondary)
                    Spacer()
                    Button("Clear", action: clearSelection)
                        .buttonStyle(.link)
                }
                .uiFont(.callout)
                .uiPadding(.horizontal, 8)
            }
        }
        .uiPadding(10)
        .frame(width: 320 * uiScale)
        .onKeyPress(.downArrow) { move(by: 1) }
        .onKeyPress(.upArrow) { move(by: -1) }
        .onKeyPress(.escape, phases: .down) { _ in
            if query.isEmpty {
                dismiss()
            } else {
                query = ""
            }
            return .handled
        }
        .onChange(of: query) { highlightedID = filteredItems.first?.id }
        .onChange(of: items.map(\.id)) {
            let filtered = filteredItems
            if !filtered.contains(where: { $0.id == highlightedID }) {
                highlightedID = filtered.first?.id
            }
        }
        .task {
            await Task.yield()
            isSearchFocused = true
        }
    }

    private var searchField: some View {
        HStack(spacing: 6 * uiScale) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(GlassInk.secondary)
            TextField(searchPrompt, text: $query)
                .textFieldStyle(.plain)
                .uiFont(.callout)
                .focused($isSearchFocused)
                .onSubmit(activateHighlighted)
                .accessibilityLabel(searchPrompt)
            if !query.isEmpty {
                Button {
                    query = ""
                    isSearchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(GlassInk.tertiary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel("Clear search")
                .transition(.opacity)
            }
        }
        .uiPadding(.horizontal, 9)
        .uiPadding(.vertical, 7)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8 * uiScale))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: query.isEmpty)
    }

    private func row(_ item: Item) -> some View {
        let isHighlighted = item.id == highlightedID
        let isSelected = selectedIDs.contains(item.id)
        let name = label(item)
        let detail = detail?(item)
        let showsCheckmarks = clearSelection != nil || !selectedIDs.isEmpty
        return Button {
            activate(item)
        } label: {
            HStack(spacing: 8 * uiScale) {
                if showsCheckmarks {
                    Image(systemName: "checkmark")
                        .uiFont(.caption)
                        .fontWeight(.semibold)
                        .frame(width: 12 * uiScale)
                        .opacity(isSelected ? 1 : 0)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1 * uiScale) {
                    Text(ChoiceSearch.emphasising(query, in: name))
                        .uiFont(.callout)
                        .lineLimit(1)
                    if let detail {
                        Text(ChoiceSearch.emphasising(query, in: detail))
                            .uiFont(.caption)
                            .lineLimit(1)
                            .opacity(0.8)
                    }
                }
                Spacer(minLength: 0)
            }
            .uiPadding(.horizontal, 8)
            .uiPadding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(
                isHighlighted ? Color(nsColor: .alternateSelectedControlTextColor) : Color.primary
            )
            .background(
                isHighlighted ? Color(nsColor: .selectedContentBackgroundColor) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6 * uiScale)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(detail.map { "\(name)\n\($0)" } ?? name)
        .accessibilityLabel(detail.map { "\(name), \($0)" } ?? name)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        // A resting pointer reports hovers as rows scroll under it; ignore those.
        .onContinuousHover(coordinateSpace: .global) { phase in
            guard case .active(let location) = phase, location != pointer.last else { return }
            pointer.last = location
            highlightedID = item.id
        }
    }

    private func move(by offset: Int) -> KeyPress.Result {
        let filtered = filteredItems
        guard !filtered.isEmpty else { return .ignored }
        let current = filtered.firstIndex { $0.id == highlightedID } ?? 0
        highlightedID = filtered[min(max(current + offset, 0), filtered.count - 1)].id
        keyboardMoves += 1
        return .handled
    }

    private func activateHighlighted() {
        guard let item = filteredItems.first(where: { $0.id == highlightedID }) else { return }
        activate(item)
    }
}

/// A reference, so tracking the pointer redraws nothing.
private final class PointerLocation {
    var last: CGPoint?
}
