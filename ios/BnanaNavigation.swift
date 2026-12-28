import SwiftUI

// Mob keeps two native slots. Keep just offsets for deeper pages, scoped
// to their stack entry so a fresh push always starts at the top.
final class BnanaPage {
    var offsets: [String: CGFloat] = [:]
}

struct BnanaScrollHistory {
    private(set) var pages = [BnanaPage(), BnanaPage()]
    private var stack: [BnanaPage] = []

    mutating func navigate(_ transition: String, from: Int, to: Int, replacing: Bool) {
        switch transition {
        case "push" where !replacing:
            stack.append(pages[from])
            pages[to] = BnanaPage()
        case "pop":
            pages[to] = stack.popLast() ?? BnanaPage()
        default:
            stack.removeAll()
            pages[to] = BnanaPage()
        }
    }
}

extension EnvironmentValues {
    @Entry var bnanaPage: BnanaPage? = nil
}

struct BnanaScrollMemory: ViewModifier {
    @Environment(\.bnanaPage) private var page
    let id: String?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let id, let page {
            content.modifier(BnanaScrollPosition(page: page, id: id))
                .id(ObjectIdentifier(page))
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct BnanaScrollPosition: ViewModifier {
    let page: BnanaPage
    let id: String
    @State private var position: ScrollPosition

    init(page: BnanaPage, id: String) {
        self.page = page
        self.id = id
        // Seed the first layout before the incoming screen slides into view.
        _position = State(initialValue: ScrollPosition(y: page.offsets[id] ?? 0))
    }

    func body(content: Content) -> some View {
        content.scrollPosition($position)
            // Only record user motion. The initial layout at zero must
            // never replace a saved offset while a view is being rebuilt.
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, y in
                if position.isPositionedByUser {
                    page.offsets[id] = y
                }
            }
    }
}
