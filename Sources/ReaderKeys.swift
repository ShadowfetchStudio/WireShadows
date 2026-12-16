import AppKit
import SwiftUI

/// Single-key reading shortcuts (J, K, N, M, S, O, Space, Shift-Space) that
/// must never fire while the user types in a search field, form or sheet.
@MainActor
enum ReaderKeys {
    enum Action: Equatable {
        case next, previous, pageDown, pageUp, biggerText
        case nextUnread, toggleRead, toggleSaved, openOriginal
    }

    /// Decide what a key press means, or nil to let the system handle it.
    static func action(characters: String, modifiers: NSEvent.ModifierFlags, typing: Bool, sheet: Bool,
                       buttonFocused: Bool = false) -> Action? {
        let flags = modifiers.intersection([.command, .control, .option, .shift])
        if flags == .command, characters == "=" { return sheet ? nil : .biggerText }
        guard !typing, !sheet, flags.isSubset(of: .shift) else { return nil }
        switch (characters.lowercased(), flags.contains(.shift)) {
        case ("j", false): return .next
        case ("k", false): return .previous
        case ("n", false): return .nextUnread
        case ("m", false): return .toggleRead
        case ("s", false): return .toggleSaved
        case ("o", false): return .openOriginal
        // With Full Keyboard Access, Space presses the focused button instead.
        case (" ", false): return buttonFocused ? nil : .pageDown
        case (" ", true): return buttonFocused ? nil : .pageUp
        default: return nil
        }
    }

    /// M, S and O act on the selected story, like their ⌘ menu equivalents.
    /// A key pressed while a change is saving is ignored, not queued, so a
    /// second press never acts on the story's state from before the first.
    static func perform(_ action: Action, on item: ReaderItem, reader: ReaderModel) {
        switch action {
        case .toggleRead: if !reader.writing { reader.change(item, .read(item.unread)) }
        case .toggleSaved: if !reader.writing { reader.bookmark(item) }
        case .openOriginal: if item.link != nil { reader.engine.openStory(item.article) }
        default: break
        }
    }

    /// True when the first responder accepts text, so letters must reach it.
    static func isTyping(_ responder: NSResponder?) -> Bool {
        if let text = responder as? NSTextView { return text.isEditable || text.isFieldEditor }
        return responder is NSTextField || responder is NSSearchField
    }

    static func isButton(_ responder: NSResponder?) -> Bool {
        responder is NSButton || responder is NSPopUpButton || responder is NSSegmentedControl
    }

    /// Scroll by one screen less a small overlap. Returns false at the end.
    @discardableResult
    static func page(_ scrollView: NSScrollView, up: Bool) -> Bool {
        guard let document = scrollView.documentView else { return false }
        let clip = scrollView.contentView
        let visible = clip.bounds
        let insets = scrollView.contentInsets
        let step = max(1, visible.height - min(48, visible.height * 0.1))
        let flipped = document.isFlipped
        let minY = flipped ? -insets.top : -insets.bottom
        let maxY = max(minY, document.frame.height - visible.height + (flipped ? insets.bottom : insets.top))
        let towardStart = flipped ? up : !up
        let target = min(maxY, max(minY, visible.origin.y + (towardStart ? -step : step)))
        guard abs(target - visible.origin.y) > 0.5 else { return false }
        clip.scroll(to: NSPoint(x: visible.origin.x, y: target))
        scrollView.reflectScrolledClipView(clip)
        return true
    }

    /// The largest vertical scroll view whose centre lies inside `region`
    /// (top-left window coordinates, as SwiftUI reports `.global` frames).
    static func scrollView(in window: NSWindow, region: CGRect) -> NSScrollView? {
        guard let root = window.contentView, !region.isEmpty else { return nil }
        var best: (NSScrollView, CGFloat)?
        func visit(_ view: NSView) {
            if let scroll = view as? NSScrollView, scroll.hasVerticalScroller || scroll.documentView != nil, !scroll.isHidden {
                let frame = scroll.convert(scroll.bounds, to: root)
                let top = root.isFlipped ? frame.minY : root.bounds.height - frame.maxY
                let center = CGPoint(x: frame.midX, y: top + frame.height / 2)
                let area = frame.width * frame.height
                if region.contains(center), area > (best?.1 ?? 0) { best = (scroll, area) }
            }
            view.subviews.forEach(visit)
        }
        visit(root)
        return best?.0
    }
}

/// Installs the reader's key monitor for the window that hosts it.
struct ReaderKeyMonitor: NSViewRepresentable {
    let reader: ReaderModel
    let readerRegion: () -> CGRect

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.attach(view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.reader = reader
        context.coordinator.region = readerRegion
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) { coordinator.detach() }

    func makeCoordinator() -> Coordinator { Coordinator(reader: reader, region: readerRegion) }

    @MainActor final class Coordinator {
        var reader: ReaderModel
        var region: () -> CGRect
        private weak var host: NSView?
        private var monitor: Any?

        init(reader: ReaderModel, region: @escaping () -> CGRect) {
            self.reader = reader
            self.region = region
        }

        func attach(_ view: NSView) {
            host = view
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                let key = KeyPress(characters: event.charactersIgnoringModifiers ?? "",
                                   modifiers: event.modifierFlags, windowNumber: event.windowNumber)
                let handled = MainActor.assumeIsolated { self.handle(key) }
                return handled ? nil : event
            }
        }

        func detach() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        struct KeyPress: Sendable {
            let characters: String
            let modifiers: NSEvent.ModifierFlags
            let windowNumber: Int
        }

        private func handle(_ event: KeyPress) -> Bool {
            guard let window = host?.window, event.windowNumber == window.windowNumber, window.isKeyWindow,
                  let action = ReaderKeys.action(characters: event.characters,
                                                 modifiers: event.modifiers,
                                                 typing: ReaderKeys.isTyping(window.firstResponder),
                                                 sheet: window.attachedSheet != nil || reader.panel != nil,
                                                 buttonFocused: ReaderKeys.isButton(window.firstResponder))
            else { return false }
            switch action {
            case .next: reader.selectAdjacent(forward: true); return true
            case .previous: reader.selectAdjacent(forward: false); return true
            case .nextUnread: reader.selectNextUnread(); return true
            case .toggleRead, .toggleSaved, .openOriginal:
                guard let item = reader.selected else { return false }
                ReaderKeys.perform(action, on: item, reader: reader)
                return true
            case .biggerText:
                reader.engine.settings.adjustReaderSize(by: 1)
                return true
            case .pageDown, .pageUp:
                guard reader.selected != nil else { return false }
                let up = action == .pageUp
                if let scroll = ReaderKeys.scrollView(in: window, region: region()), ReaderKeys.page(scroll, up: up) {
                    return true
                }
                // At the end of a story, Space moves on to the next one.
                if !up { reader.selectAdjacent(forward: true) }
                return true
            }
        }
    }
}
