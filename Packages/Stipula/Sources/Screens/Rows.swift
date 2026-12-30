import Stipula
import SwiftUI

/// Lines under each other on one card, for a list that is read at a glance.
struct Rows<Item, ID: Hashable, Content: View>: View {
  let items: [Item]
  let id: KeyPath<Item, ID>
  @ViewBuilder let content: (Item) -> Content

  var body: some View {
    VStack(spacing: 0) {
      ForEach(items, id: id) { item in
        if item[keyPath: id] != items.first?[keyPath: id] {
          Divider().padding(.leading, 60).padding(.trailing, 16)
        }
        content(item)
      }
    }
    .card()
  }
}

/// An image that tells it from the others, what it is called, and one thing about it.
struct Row<Lead: View>: View {
  enum End {
    case nothing
    /// Says that the line opens something, where nothing else stands at its end.
    case chevron
    case time(String)
  }

  let title: String
  var caption: String?
  var end = End.nothing
  @ViewBuilder let mark: Lead
  @Environment(\.dynamicTypeSize) private var typeSize

  /// Beside large letters a time would take the room of the title.
  private var isTall: Bool { typeSize.isAccessibilitySize }

  var body: some View {
    HStack(spacing: 14) {
      mark
      VStack(alignment: .leading, spacing: 3) {
        Text(title).letters(.row).lineLimit(isTall ? 5 : 2)
        if let caption { small(caption).lineLimit(isTall ? 2 : 1) }
        if isTall, case .time(let time) = end { small(time) }
      }
      Spacer(minLength: 0)
      switch end {
      case .nothing: EmptyView()
      case .chevron:
        small(Image(systemName: "chevron.right")).accessibilityHidden(true)
      case .time(let time): if !isTall { small(time).fixedSize() }
      }
    }
    .multilineTextAlignment(.leading)
    .padding(.leading, 14).padding(.trailing, 16).padding(.vertical, 10)
    .frame(minHeight: 60)
    .contentShape(.rect)
  }

  private func small(_ text: String) -> some View { small(Text(text)) }
  private func small(_ shown: some View) -> some View {
    shown.letters(.caption).foregroundStyle(Quiet())
  }
}

/// The parts of a screen, one of which is open, each with how many things are in it.
struct Tabs<Part: Hashable>: View {
  struct Item {
    let part: Part
    let title: String
    let paint: Paint?
    let count: Int
  }

  let items: [Item]
  @Binding var open: Part

  var body: some View {
    HStack(spacing: 0) {
      ForEach(items, id: \.part) { item in
        Button {
          open = item.part
        } label: {
          HStack(spacing: 6) {
            if let paint = item.paint { Circle().fill(paint).frame(width: 7, height: 7) }
            Text(item.title)
            Text(verbatim: "\(item.count)").monospacedDigit().foregroundStyle(Quiet())
          }
          .lineLimit(1).minimumScaleFactor(0.7)
          .padding(.horizontal, 6)
          .frame(maxWidth: .infinity, minHeight: 44)
          .background(.primary.opacity(item.part == open ? 0.2 : 0), in: .capsule)
          .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(item.part == open ? .isSelected : [])
      }
    }
    .letters(.label)
    .keepsInShape()
    .padding(4)
    .background(Paper(), in: .capsule)
    .overlay { Capsule().strokeBorder(.primary.opacity(0.1)).allowsHitTesting(false) }
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isTabBar)
  }
}

/// A task that is being worked on, with what its session does now.
struct StartedRow<Lead: View>: View {
  let open: OpenTask
  let desk: Desk
  @ViewBuilder let mark: Lead

  var body: some View {
    NavigationLink(value: Screen.task(open.task.id)) {
      Row(title: open.task.title, caption: doing, end: seen) { mark }
    }
    .buttonStyle(.plain)
  }

  private var seen: Row<Lead>.End {
    open.holder.map { .time(Date(milliseconds: $0.lastSeen).ago) } ?? .nothing
  }
  private var doing: String? {
    // An old note may be of a session that has left since.
    guard desk.unreadPast == nil, let note = desk.past.notes[open.task.id] else { return nil }
    return note.needs == nil
      ? Block.firstLine(of: note.words) : words("Has something for you to do")
  }
}

/// Work an agent proposes, with why, to be accepted without opening it.
struct ProposedRow<Lead: View>: View {
  let open: OpenTask
  let desk: Desk
  @ViewBuilder let mark: Lead

  var body: some View {
    HStack(spacing: 0) {
      NavigationLink(value: Screen.task(open.task.id)) {
        Row(title: open.task.title, caption: caption) { mark }
      }
      Button {
        Task { await desk.accept(open.task.id) }
      } label: {
        Image(systemName: "checkmark").letters(.label).keepsInShape()
          .frame(width: 34, height: 34)
          .background(.primary.opacity(0.12), in: .circle)
          .frame(width: 58).frame(minHeight: 60)
          .contentShape(.rect)
      }
      .disabled(desk.busy.contains(.task(open.task.id)))
      .accessibilityLabel(words("Accept"))
      .accessibilityValue(open.task.title)
    }
    .buttonStyle(.plain)
  }

  private var caption: String? {
    let parts = [open.task.kind?.title, Block.firstLine(of: open.task.words)].compactMap(\.self)
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}
