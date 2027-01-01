// Copyright (c) 2026 Saivion Hayes
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, and distribute the Software as part of
// an application, website, or product, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// Commons Clause Restriction
//
// You may use this Software, including for any commercial purpose, so long as
// you do not sell, sublicense, or redistribute the components themselves, whether
// alone, in a bundle, or as a ported version.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

import SwiftUI
import AppKit

// Adapted from the supplied MentionField. The AppKit editor retains native scrolling,
// selection, marked text and caret positioning while applying mention attributes.
/// The @ being typed at the end of the text, if any: `text` is what follows the @, and `range` covers the @ and it.
struct MentionQuery {
    var text: String
    var range: Range<String.Index>

    init?(in source: String) {
        guard let at = source.lastIndex(of: "@") else { return nil }
        if at > source.startIndex {
            let before = source[source.index(before: at)]
            guard before.isWhitespace else { return nil }
        }
        let after = source[source.index(after: at)...]
        guard after.count <= 24, !after.contains(where: \.isNewline), !after.hasPrefix(" ") else { return nil }
        // Two spaces in a row end the query.
        guard !after.contains("  ") else { return nil }
        text = String(after)
        range = at..<source.endIndex
    }
}


struct ChatMention: Identifiable {
  let name: String
  let symbol: String
  let detail: String
  var id: String { name }

  static func choices(_ machine: String) -> [Self] {
    let items = [
      Self(name: "VertexAI", symbol: "sparkles", detail: "Linux assistant"),
      Self(name: machine, symbol: "apple.terminal", detail: "Current machine"),
      Self(name: "CPU", symbol: "cpu", detail: "Load and cores"),
      Self(name: "Memory", symbol: "memorychip", detail: "RAM and swap"),
      Self(name: "Disk", symbol: "internaldrive", detail: "Space and inodes"),
      Self(name: "Services", symbol: "gearshape.2", detail: "System health"),
      Self(name: "Kernel", symbol: "gear", detail: "Linux version"),
      Self(name: "Uptime", symbol: "clock", detail: "Time since boot")
    ]
    var seen = Set<String>()
    return items.filter { seen.insert($0.name.lowercased()).inserted }
  }

  static func matches(_ query: MentionQuery, in choices: [Self]) -> [Self] {
    choices.filter { item in
      query.text.isEmpty || item.name.range(of: query.text,
        options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
    }
  }

  static func ranges(in source: String, choices: [Self]) -> [NSRange] {
    let names = Set(choices.map { "@" + $0.name.lowercased() })
    let pattern = #"(?<!\S)@[A-Za-z0-9-]+"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let text = source as NSString
    return regex.matches(in: source, range: NSRange(location: 0, length: text.length))
      .map(\.range).filter { names.contains(text.substring(with: $0).lowercased()) }
  }
}

struct MentionField: View {
  @Binding var text: String
  let machine: String
  let focusRequest: Int
  let send: () -> Void
  @ViewState private var query: MentionQuery?
  @ViewState private var index = 0
  @ViewState private var height: CGFloat = 20
  @ViewState private var focused = false
  @ViewState private var editor: NSTextView?
  @Environment(\.accessibilityReduceMotion) private var reduced

  private var choices: [ChatMention] { ChatMention.choices(machine) }
  private var matches: [ChatMention] { query.map { ChatMention.matches($0, in: choices) } ?? [] }

  private func pick(_ item: ChatMention) {
    guard let editor, let current = editorQuery(editor) else { return }
    let caret = editor.selectedRange().location
    let length = current.text.utf16.count + 1
    editor.insertText("@" + item.name + " ", replacementRange: NSRange(location: caret - length, length: length))
    query = nil
    editor.window?.makeFirstResponder(editor)
  }

  private func editorQuery(_ view: NSTextView) -> MentionQuery? {
    let selection = view.selectedRange()
    guard selection.length == 0, selection.location <= view.string.utf16.count,
          !view.hasMarkedText(), view.window?.firstResponder === view else { return nil }
    return MentionQuery(in: (view.string as NSString).substring(to: selection.location))
  }

  private func handle(_ key: Selector) -> Bool {
    let items = matches
    if !items.isEmpty {
      switch key {
      case #selector(NSResponder.moveDown(_:)): index = (index + 1) % items.count
      case #selector(NSResponder.moveUp(_:)): index = (index + items.count - 1) % items.count
      case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertNewline(_:)):
        pick(items[min(index, items.count - 1)])
      case #selector(NSResponder.cancelOperation(_:)): query = nil
      default: return false
      }
      return true
    }
    if key == #selector(NSResponder.insertNewline(_:)) {
      send()
      return true
    }
    return false
  }

  var body: some View {
    let items = matches
    VStack(alignment: .leading, spacing: 8) {
      if !items.isEmpty {
        ScrollViewReader { reader in
          ScrollView {
            VStack(spacing: 2) {
              ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                Button { pick(item) } label: {
                  HStack(spacing: 8) {
                    Image(systemName: item.symbol).foregroundStyle(Color.neon)
                      .frame(width: 26, height: 26).background(Color.neon.opacity(0.11), in: Circle())
                    Text(item.name).fontWeight(.medium).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(item.detail).font(.caption).foregroundStyle(Color.muted).lineLimit(1)
                  }
                  .padding(.horizontal, 7).frame(height: 36)
                  .background(Color.neon.opacity(i == index ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 9))
                  .contentShape(Rectangle())
                }.buttonStyle(ChatButton()).accessibilityLabel("Mention " + item.name).id(i)
              }
            }
          }.frame(height: CGFloat(min(4, items.count)) * 38)
            .onChange(of: index) { _, next in reader.scrollTo(next) }
        }.padding(6).glass(14, 0.09)
          .transition(reduced ? .identity : .opacity.combined(with: .offset(y: 5)))
      }
      HStack(alignment: .bottom, spacing: 6) {
        Button {
          guard let editor else { return }
          editor.window?.makeFirstResponder(editor)
          let prefix = (editor.string as NSString).substring(to: editor.selectedRange().location)
          editor.insertText(prefix.isEmpty || prefix.last?.isWhitespace == true ? "@" : " @",
                            replacementRange: editor.selectedRange())
        } label: {
          Image(systemName: "at").font(.system(size: 16, weight: .medium))
            .foregroundStyle(Color.neon).frame(width: 23, height: 26)
        }.help("Mention a machine or topic").accessibilityLabel("Add mention")
        ZStack(alignment: .topLeading) {
          if text.isEmpty {
            Text("Ask VertexAI or type @…").foregroundStyle(Color.muted).font(.system(size: 14))
              .allowsHitTesting(false)
          }
          MentionEditor(text: $text, height: $height, editor: $editor, focused: $focused, choices: choices, handle: handle) { view in
            query = editorQuery(view)
            index = 0
          }
        }.frame(height: height).padding(.vertical, 3)
        Button(action: send) {
          Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold))
            .foregroundStyle(text.isEmpty ? Color.muted : .white)
            .frame(width: 28, height: 28)
            .background(LinearGradient(colors: text.isEmpty ? [.white.opacity(0.14), .white.opacity(0.06)] : [Color.neon, .blue],
                                       startPoint: .top, endPoint: .bottom), in: Circle())
            .scaleEffect(reduced || !text.isEmpty ? 1 : 0.9)
        }.accessibilityLabel("Send to VertexAI")
          .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > 4000)
      }.padding(10)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(
          focused || !text.isEmpty ? Color.neon.opacity(0.8) : Color.white.opacity(0.22)))
        .shadow(color: Color.neon.opacity(focused ? 0.22 : 0), radius: 8)
        .animation(reduced ? nil : .easeOut(duration: 0.18), value: focused)
        .animation(reduced ? nil : .easeOut(duration: 0.18), value: text.isEmpty)
    }
    .animation(reduced ? nil : .easeOut(duration: 0.14), value: items.isEmpty)
    .onChange(of: focusRequest) { _, _ in
      if let editor { editor.window?.makeFirstResponder(editor) }
    }
  }
}

private struct MentionEditor: NSViewRepresentable {
  @Binding var text: String
  @Binding var height: CGFloat
  @Binding var editor: NSTextView?
  @Binding var focused: Bool
  let choices: [ChatMention]
  let handle: (Selector) -> Bool
  let changed: (NSTextView) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSTextView.scrollableTextView()
    let view = scroll.documentView as! NSTextView
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = false
    view.drawsBackground = false
    view.isRichText = false
    view.allowsUndo = true
    view.isAutomaticQuoteSubstitutionEnabled = false
    view.isAutomaticDashSubstitutionEnabled = false
    view.isAutomaticTextReplacementEnabled = false
    view.isAutomaticSpellingCorrectionEnabled = false
    view.textContainerInset = .zero
    view.textContainer?.lineFragmentPadding = 0
    view.insertionPointColor = NSColor(Color.neon)
    view.setAccessibilityLabel("Ask VertexAI")
    view.font = .systemFont(ofSize: 14)
    view.delegate = context.coordinator
    DispatchQueue.main.async {
      editor = view
      view.window?.makeFirstResponder(view)
      context.coordinator.refresh(view)
    }
    return scroll
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let view = scroll.documentView as? NSTextView else { return }
    context.coordinator.parent = self
    if !view.hasMarkedText(), view.string != text {
      view.string = text
      view.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
      DispatchQueue.main.async { context.coordinator.refresh(view) }
    }
  }

  @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: MentionEditor
    init(_ parent: MentionEditor) { self.parent = parent }

    func refresh(_ view: NSTextView) {
      guard !view.hasMarkedText(), let storage = view.textStorage else { return }
      let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14),
                                                .foregroundColor: NSColor.labelColor]
      storage.beginEditing()
      storage.setAttributes(base, range: NSRange(location: 0, length: storage.length))
      for range in ChatMention.ranges(in: view.string, choices: parent.choices) {
        storage.addAttributes([.foregroundColor: NSColor(Color.neon),
          .backgroundColor: NSColor(Color.neon).withAlphaComponent(0.12)], range: range)
      }
      storage.endEditing()
      view.typingAttributes = base
      if let layout = view.layoutManager, let container = view.textContainer {
        layout.ensureLayout(for: container)
        parent.height = min(106, max(20, ceil(layout.usedRect(for: container).height) + 2))
      }
      parent.changed(view)
    }

    func textDidChange(_ notification: Notification) {
      guard let view = notification.object as? NSTextView else { return }
      parent.text = view.string
      refresh(view)
    }
    func textViewDidChangeSelection(_ notification: Notification) {
      if let view = notification.object as? NSTextView { parent.changed(view) }
    }
    func textDidBeginEditing(_ notification: Notification) {
      parent.focused = true
    }
    func textDidEndEditing(_ notification: Notification) {
      parent.focused = false
      if let view = notification.object as? NSTextView { parent.changed(view) }
    }
    func textView(_ view: NSTextView, doCommandBy key: Selector) -> Bool {
      if view.hasMarkedText() { return false }
      if key == #selector(NSResponder.insertNewline(_:)),
         NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
        view.insertNewlineIgnoringFieldEditor(nil)
        return true
      }
      if key == #selector(NSResponder.deleteBackward(_:)), view.selectedRange().length == 0 {
        let caret = view.selectedRange().location
        if let token = ChatMention.ranges(in: view.string, choices: parent.choices)
          .first(where: { $0.location < caret && caret <= NSMaxRange($0) }) {
          view.insertText("", replacementRange: token)
          return true
        }
      }
      return parent.handle(key)
    }
  }
}
