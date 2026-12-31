import SwiftUI
import WebKit

@objc(BnanaBlogEditor)
public final class BnanaBlogEditor: NSObject {
    @objc public static func registerView() {
        MobNativeViewRegistry.shared.register("Bnana_BlogEditor") { props, send in
            guard let id = props["draft_id"] as? Int, let path = props["preview_path"] as? String
            else { return AnyView(EmptyView()) }
            return AnyView(BlogEditor(id: id, previewURL: URL(fileURLWithPath: path),
                                      props: props, send: send).id(id))
        }
    }
}

private struct BlogEditor: UIViewRepresentable {
    let id: Int
    let previewURL: URL
    let props: [String: Any]
    let send: MobNativeSend

    func makeUIView(context: Context) -> BlogEditorView {
        BlogEditorView(id: id, previewURL: previewURL, props: props, send: send)
    }

    func updateUIView(_ view: BlogEditorView, context: Context) {
        // A save acknowledgement can trail the next edit. Never replace the
        // live text, undo stack, selection or marked text with a render echo.
        view.send = send
        view.receive(props)
        view.updateSaveState(props["save_state"] as? String)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: BlogEditorView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }
}

final class BlogEditorView: UIView, UITextViewDelegate, WKNavigationDelegate {
    private let draftID: Int
    private let previewURL: URL
    var send: MobNativeSend
    private let back = UIButton(type: .system)
    private let mode = UISegmentedControl(items: ["Editing", "Viewing"])
    private let insert = UIButton(type: .system)
    private let status = UILabel()
    private let heading = UITextView()
    // Use contiguous layout so even a distant paragraph has a stable rect
    // immediately after the text container changes width.
    private let markdown = UITextView(usingTextLayoutManager: false)
    private let headingHint = UILabel()
    private let bodyHint = UILabel()
    private let divider = UIView()
    private var preview: WKWebView?
    private var landscape = false
    private var saveFailed = false
    private var sequence = 0
    private var receiving = false
    private var lastCursor = 0
    private var rotationAnchor: ReadingPosition?

    init(id: Int, previewURL: URL, props: [String: Any], send: @escaping MobNativeSend) {
        self.draftID = id
        self.sequence = props["edit_sequence"] as? Int ?? 0
        self.previewURL = previewURL
        self.send = send
        super.init(frame: .zero)
        overrideUserInterfaceStyle = .dark
        backgroundColor = .black

        back.setImage(UIImage(systemName: "chevron.backward"), for: .normal)
        back.accessibilityLabel = "Back to blogs"
        back.addAction(UIAction { [weak self] _ in self?.report("back") }, for: .touchUpInside)
        mode.selectedSegmentIndex = props["editor_mode"] as? String == "preview" ? 1 : 0
        mode.addAction(UIAction { [weak self] _ in
            self?.showMode()
            self?.report("view_state")
        }, for: .valueChanged)
        insert.setImage(UIImage(systemName: "plus.circle.fill"), for: .normal)
        insert.setPreferredSymbolConfiguration(.init(pointSize: 23), forImageIn: .normal)
        insert.accessibilityLabel = "Insert component"
        insert.showsMenuAsPrimaryAction = true
        insert.menu = UIMenu(title: "Add a block", children: Self.blocks.map { label, snippet in
            UIAction(title: label) { [weak self] _ in self?.insertBlock(snippet) }
        })
        status.font = .systemFont(ofSize: 12)
        status.backgroundColor = .black
        status.textAlignment = .center
        status.isUserInteractionEnabled = false
        [markdown, back, mode, insert, status].forEach(addSubview)

        heading.font = .systemFont(ofSize: 30, weight: .bold)
        heading.isScrollEnabled = false
        heading.textContainerInset = .zero
        heading.text = props["draft_title"] as? String ?? ""
        heading.accessibilityLabel = "Heading"
        headingHint.text = "Untitled thought"
        let bodyFont = UIFont(name: "FiraCode-Regular", size: 17) ?? .monospacedSystemFont(ofSize: 17, weight: .regular)
        markdown.smartQuotesType = .no
        markdown.smartDashesType = .no
        markdown.keyboardDismissMode = .interactive
        markdown.layoutManager.allowsNonContiguousLayout = false
        markdown.alwaysBounceVertical = true
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        let attributes: [NSAttributedString.Key: Any] = [
            .font: bodyFont, .foregroundColor: UIColor.label, .paragraphStyle: paragraph
        ]
        markdown.attributedText = NSAttributedString(string: props["markdown"] as? String ?? "", attributes: attributes)
        markdown.typingAttributes = attributes
        markdown.accessibilityLabel = "Markdown"
        bodyHint.text = "Start wherever you are…"
        lastCursor = min(max(0, props["cursor"] as? Int ?? 0), markdown.textStorage.length)
        markdown.selectedRange = NSRange(location: lastCursor, length: 0)
        for (field, hint) in [(heading, headingHint), (markdown, bodyHint)] {
            field.backgroundColor = .black
            field.contentInsetAdjustmentBehavior = .never
            field.textContainer.lineFragmentPadding = 0
            field.delegate = self
            hint.font = field === markdown ? bodyFont : field.font
            hint.textColor = .secondaryLabel
            hint.isHidden = !field.text.isEmpty
            hint.isAccessibilityElement = false
            field.addSubview(hint)
        }
        divider.backgroundColor = .separator
        markdown.addSubview(heading)
        markdown.addSubview(divider)
        showMode()
    }

    required init?(coder: NSCoder) { fatalError("Use init(id:previewURL:props:send:)") }

    func receive(_ props: [String: Any]) {
        guard props["edit_sequence"] as? Int == sequence,
              props["save_state"] as? String != "saving",
              heading.markedTextRange == nil, markdown.markedTextRange == nil,
              let title = props["draft_title"] as? String, let body = props["markdown"] as? String,
              title != heading.text || body != markdown.text else { return }

        receiving = true
        defer { receiving = false }
        replace(heading, with: title)
        replace(markdown, with: body)
        headingHint.isHidden = !title.isEmpty
        bodyHint.isHidden = !body.isEmpty
        rotationAnchor = nil
        setNeedsLayout()
        if let preview { renderPreview(preview) }
        report("applied")
    }

    // Move both ends of a selection by the actual UTF-16 change before it.
    private func replace(_ field: UITextView, with text: String) {
        let old = field.text ?? ""
        guard old != text else { return }
        let prefix = zip(old, text).prefix { $0 == $1 }.count
        let before = old.dropFirst(prefix)
        let after = text.dropFirst(prefix)
        let suffix = zip(before.reversed(), after.reversed()).prefix { $0 == $1 }.count
        let range = NSRange(location: old.prefix(prefix).utf16.count, length: before.dropLast(suffix).utf16.count)
        let insert = String(after.dropLast(suffix))
        let selection = field.selectedRange
        let scroll = field.contentOffset
        func move(_ offset: Int) -> Int {
            if offset <= range.location { return offset }
            return max(range.location, offset - range.length) + insert.utf16.count
        }
        let start = move(selection.location)
        let attributes = field.typingAttributes
        field.textStorage.replaceCharacters(in: range, with: NSAttributedString(string: insert, attributes: attributes))
        field.selectedRange = NSRange(location: start, length: move(NSMaxRange(selection)) - start)
        field.typingAttributes = attributes
        field.contentOffset = scroll
    }

    func updateSaveState(_ state: String?) {
        if saveFailed != (state == "error") { setNeedsLayout() }
        saveFailed = state == "error"
        switch state {
        case "saving": status.text = "Saving…"
        case "saved", nil: status.text = "Saved locally"
        case "error": status.text = "Save failed"
        default: status.text = state
        }
        status.textColor = saveFailed ? .systemRed : .secondaryLabel
        status.isHidden = landscape && !saveFailed
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        // Mob already avoids the top and keyboard. Its push animation starts
        // outside the window, so the editor's screen coordinates aren't stable.
        var insets = window?.safeAreaInsets ?? .zero
        if let window, bounds.height < window.bounds.height - insets.top - 1 { insets.bottom = 0 }
        insets.top = 0
        let safe = bounds.inset(by: insets)
        // The on-screen keyboard shortens the editor even on a portrait iPad.
        let viewport = window?.bounds ?? bounds
        let wide = viewport.width > viewport.height
        let barHeight: CGFloat = wide ? 0 : 52
        let footer: CGFloat = wide && !saveFailed ? 0 : 24
        let frame = CGRect(x: safe.minX, y: safe.minY + barHeight, width: safe.width,
                           height: max(0, safe.height - barHeight - footer))
        let reflow = markdown.bounds.width != frame.width || wide != landscape
        let initial = markdown.bounds.width == 0
        // A rotation can produce several intermediate widths. Keep the same
        // character through all of them and through an immediate return trip.
        if reflow && !initial && rotationAnchor == nil {
            rotationAnchor = readingPosition()
        }
        landscape = wide
        back.isHidden = wide
        mode.isHidden = wide
        insert.isHidden = wide || preview != nil
        status.isHidden = wide && !saveFailed
        back.frame = CGRect(x: safe.minX + 4, y: safe.minY + 4, width: 44, height: 44)
        mode.frame = CGRect(x: safe.minX + 56, y: safe.minY + 10, width: safe.width - 112, height: 32)
        insert.frame = CGRect(x: safe.maxX - 48, y: safe.minY + 4, width: 44, height: 44)
        preview?.frame = frame
        status.frame = CGRect(x: safe.minX, y: safe.maxY - 26, width: safe.width, height: 24)

        markdown.frame = frame
        let padding: CGFloat = wide ? 10 : 16
        let width = max(1, frame.width - 2 * padding)
        if wide && heading.isFirstResponder { heading.resignFirstResponder() }
        heading.isHidden = wide
        divider.isHidden = wide
        let height = max(38, ceil(heading.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
        heading.frame = CGRect(x: padding, y: 14, width: width, height: height)
        headingHint.frame = heading.bounds
        divider.frame = CGRect(x: padding, y: heading.frame.maxY + 12, width: width, height: 1)
        let top: CGFloat = wide ? 5 : divider.frame.maxY + 16
        let inset = UIEdgeInsets(top: top, left: padding, bottom: wide ? 5 : 12, right: padding)
        if markdown.textContainerInset != inset { markdown.textContainerInset = inset }
        bodyHint.frame = CGRect(x: padding, y: top, width: width, height: ceil(bodyHint.font.lineHeight))
        if reflow, let rotationAnchor {
            restore(rotationAnchor)
        } else if initial && lastCursor > 0 {
            markdown.layoutManager.ensureLayout(for: markdown.textContainer)
            markdown.scrollRangeToVisible(markdown.selectedRange)
        }
    }

    // Store a text position, not a percentage of a differently wrapped document.
    private enum ReadingPosition {
        case start, end
        case passage(UITextPosition, CGFloat)
    }

    private func readingPosition() -> ReadingPosition? {
        let visible = markdown.bounds
        guard visible.height > 0 else { return nil }
        let bottom = markdown.contentSize.height - visible.height
        let point = CGPoint(x: visible.midX, y: visible.midY)
        var position = markdown.closestPosition(to: point)
        if markdown.isFirstResponder, let cursor = markdown.selectedTextRange?.start,
           visible.intersects(markdown.caretRect(for: cursor)) {
            position = cursor
        } else if bottom > 0 && visible.minY >= bottom - 1 {
            return .end
        } else if visible.minY <= 0 {
            return .start
        }
        guard let position else { return nil }
        let y = markdown.caretRect(for: position).midY - visible.minY
        return .passage(position, y / visible.height)
    }

    private func restore(_ anchor: ReadingPosition) {
        markdown.layoutManager.ensureLayout(for: markdown.textContainer)
        markdown.layoutIfNeeded()
        let bottom = max(0, markdown.contentSize.height - markdown.bounds.height)
        let y: CGFloat
        switch anchor {
        case .start: y = 0
        case .end: y = bottom
        case let .passage(position, fraction):
            let caret = markdown.caretRect(for: position)
            let margin = caret.height / 2
            let visibleY = min(markdown.bounds.height - margin, max(margin, fraction * markdown.bounds.height))
            y = caret.midY - visibleY
        }
        markdown.contentOffset = CGPoint(x: 0, y: min(bottom, max(0, y)))
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        rotationAnchor = nil
    }

    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        rotationAnchor = nil
    }

    private func report(_ event: String) {
        if event == "change" { sequence += 1 }
        lastCursor = markdown.selectedRange.location
        var payload: [String: Any] = ["draft_id": draftID, "cursor": lastCursor, "sequence": sequence,
                                     "mode": mode.selectedSegmentIndex == 1 ? "preview" : "edit"]
        if event != "view_state" {
            payload["title"] = heading.text
            payload["body"] = markdown.text
        }
        send(event, payload)
    }

    func textViewDidChange(_ textView: UITextView) {
        guard !receiving else { return }
        rotationAnchor = nil
        headingHint.isHidden = !heading.text.isEmpty
        bodyHint.isHidden = !markdown.text.isEmpty
        if textView === heading { setNeedsLayout() }
        report("change")
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard !receiving, textView === markdown, lastCursor != markdown.selectedRange.location else { return }
        rotationAnchor = nil
        report("view_state")
    }

    private static let blocks = [
        ("Info callout", "> (info) **Note** Write something helpful here"),
        ("Danger callout", "> (danger) **Careful** Write the warning here"),
        ("Card", "> (card) Put the card content here"),
        ("Titled card", "> (card: \"Card title\") Put the card content here"),
        ("Expandable", "> (details: \"Read more\")\n> Hidden details go here"),
        ("Image", "![Image description](/images/blog/image.jpg \"Optional caption\")"),
        ("Link", "[Link title](https://example.com)"),
        ("Separator", "---"),
        ("Code block", "```elixir filename=\"example.ex\"\nIO.puts(\"hello\")\n```")
    ]

    private func insertBlock(_ snippet: String) {
        let selection = markdown.selectedRange
        let text = markdown.text as NSString
        let end = NSMaxRange(selection)
        let prefix = selection.location > 0 && text.character(at: selection.location - 1) != 10 ? "\n\n" : ""
        let suffix = end < text.length && text.character(at: end) != 10 ? "\n\n" : ""
        markdown.becomeFirstResponder()
        markdown.insertText(prefix + snippet + suffix)
        markdown.scrollRangeToVisible(markdown.selectedRange)
    }

    private func showMode() {
        endEditing(true)
        preview?.removeFromSuperview()
        preview = nil
        markdown.isHidden = mode.selectedSegmentIndex == 1
        if markdown.isHidden {
            let web = WKWebView()
            web.isOpaque = false
            web.scrollView.contentInsetAdjustmentBehavior = .never
            web.navigationDelegate = self
            insertSubview(web, belowSubview: status)
            preview = web
            let priv = previewURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            web.loadFileURL(previewURL, allowingReadAccessTo: priv)
        }
        setNeedsLayout()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === preview else { return }
        renderPreview(webView)
    }

    private func renderPreview(_ webView: WKWebView) {
        webView.callAsyncJavaScript("renderPreview(title, body)",
            arguments: ["title": heading.text ?? "", "body": markdown.text ?? ""], in: nil, in: .page)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url == previewURL ? .allow : .cancel)
    }
}
