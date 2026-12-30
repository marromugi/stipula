import Stipula
import SwiftUI

/// All that happened, from the last thing to the first.
struct HistoryList: View {
  let events: [Event]
  let answered: [Int: String]
  let rewritten: Set<Int>

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(events, id: \.seq) { event in
        if event.seq != events.first?.seq { EntryDivider() }
        EventRow(
          event: event, question: event.decision.flatMap { answered[$0] },
          isRewritten: event.decision.map(rewritten.contains) ?? false)
      }
    }
  }
}

/// What was said or done, and under it what kind of thing that is, and when.
private struct EventRow: View {
  let event: Event
  let question: String?
  let isRewritten: Bool

  private var caption: String? {
    isRewritten ? words("Agreed again, in place of an earlier one") : event.caption
  }

  var body: some View {
    let time = Date(milliseconds: event.at).stamp
    Entry(glyph: event.glyph, paint: event.paint) {
      VStack(alignment: .leading, spacing: 8) {
        if let question { AnsweredLine(question: question) }
        Group {
          if let written = event.written {
            MarkdownText(text: written).lineSpacing(4).textSelection(.enabled)
          } else {
            Text(event.detail ?? event.title).lineSpacing(4)
          }
        }
        .letters(.row)
        Text(verbatim: [caption, time].compactMap(\.self).joined(separator: " · "))
          .letters(.caption).foregroundStyle(Quiet())
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    // As one element, links in what was written could not be opened one by one.
    .accessibilityElement(children: event.written == nil ? .combine : .contain)
  }
}

/// What a list of what happened, or was decided, is made of: a sign, and the words beside it.
struct Entry<Content: View>: View {
  let glyph: Glyph
  let paint: Paint?
  @ViewBuilder let content: Content
  /// From the foot of the letters of a line to its middle.
  @ScaledMetric(relativeTo: .subheadline) private var middle = 5

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 14) {
      Icon(glyph, size: 18)
        .foregroundStyle(paint.map(AnyShapeStyle.init) ?? AnyShapeStyle(Quiet()))
        // Its middle at the middle of the first line.
        .alignmentGuide(.firstTextBaseline) { [middle] in $0[VerticalAlignment.center] + middle }
      content.frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.vertical, 16)
  }
}
/// Over an answer, the question it was given to.
struct AnsweredLine: View {
  let question: String

  var body: some View {
    Text(Block.firstLine(of: question) ?? question).lineLimit(2)
      .letters(.label).lineSpacing(3).foregroundStyle(Quiet())
  }
}
/// Begins where the words of an entry do.
struct EntryDivider: View {
  @ScaledMetric(relativeTo: .subheadline) private var icon = 18

  var body: some View { Divider().padding(.leading, icon + 14) }
}

/// Whether the person agreed to something, allowed it, or a session chose it by itself.
enum Choice {
  case allowed, agreed, sessions

  init(_ agreement: Agreement) { self = agreement.isPermission == true ? .allowed : .agreed }
  fileprivate init(_ decided: DecidedEvent.DetailPayload) {
    self =
      decided.isPermission == true ? .allowed : decided.source == .session ? .sessions : .agreed
  }

  var glyph: Glyph {
    switch self {
    case .allowed: .permission
    case .agreed: .agreement
    case .sessions: .decision
    }
  }
  var paint: Paint? {
    switch self {
    case .allowed: .allowed
    case .agreed: .agreed
    case .sessions: nil
    }
  }
  var title: String {
    switch self {
    case .allowed: words("You allowed it")
    case .agreed: words("Agreed with you")
    case .sessions: words("The session decided")
    }
  }
}

extension Event {
  fileprivate var decision: Int? {
    if case .decided(let event) = self { event.detail.decision } else { nil }
  }
  fileprivate var glyph: Glyph {
    switch self {
    case .projectAdded: .projects
    case .taskAdded: .add
    case .taskEdited: .change
    case .stateChanged(let event):
      switch event.detail.after {
      case .proposed: .add
      case .ready: .permission
      case .done: .done
      case .dropped: .dropped
      }
    case .claimed: .start
    case .moved: .branch
    case .overlapped: .warning
    case .waitAdded, .waitRemoved: .wait
    case .targetEnded(let event): event.detail.how == .done ? .done : .dropped
    case .claimEnded: .stop
    case .noted: .note
    case .asked: .question
    case .decided(let event): Choice(event.detail).glyph
    }
  }
  fileprivate var paint: Paint? {
    switch self {
    case .asked: .waiting
    case .decided(let event): Choice(event.detail).paint
    case .claimed: .working
    case .stateChanged(let event):
      switch event.detail.after {
      case .ready: .allowed
      case .done: .finished
      case .proposed, .dropped: nil
      }
    default: nil
    }
  }
  /// What stands before the time: what kind of thing it is, where the words over it don't say so.
  fileprivate var caption: String? {
    switch self {
    case .decided(let event): Choice(event.detail).title
    case .stateChanged(let event) where event.detail.after == .ready: words("You allowed it")
    default: detail == nil ? nil : title
    }
  }
  var title: String {
    switch self {
    case .projectAdded: words("Project added")
    case .taskAdded: words("Task added")
    case .taskEdited: words("Task changed")
    case .stateChanged(let event):
      switch event.detail.after {
      case .proposed: words("Proposed")
      case .ready: words("This task was accepted")
      case .done: words("Done")
      case .dropped: words("Dropped")
      }
    case .claimed: words("Work started")
    case .moved: words("Work moved")
    case .overlapped(let event): words("Touches the same files as \(event.detail.with)")
    case .waitAdded: words("Wait added")
    case .targetEnded(let event):
      event.detail.how == .done
        ? words("“\(event.detail.onTask)” is done") : words("“\(event.detail.onTask)” was dropped")
    case .waitRemoved: words("Wait removed")
    case .claimEnded: words("Work stopped")
    case .noted: words("Note")
    case .asked: words("Question")
    case .decided: words("Decision")
    }
  }
  /// What someone wrote in sentences, in Markdown. Names and paths are none.
  fileprivate var written: String? {
    switch self {
    case .waitAdded, .waitRemoved, .claimEnded, .noted, .asked, .decided: detail
    default: nil
    }
  }
  /// What was written with it.
  var detail: String? {
    switch self {
    case .projectAdded(let event): event.detail.name
    case .taskEdited(let event): event.detail.after.title
    case .claimed(let event): event.detail.branch
    case .moved(let event): event.detail.branch
    case .overlapped(let event): event.detail.touches.joined(separator: "\n")
    case .waitAdded(let event): event.detail.why
    case .waitRemoved(let event): event.detail.why
    case .claimEnded(let event): event.detail.why
    case .noted(let event):
      event.detail.needs.map { "\(event.detail.note)\n\n**\(words("For you to do"))**\n\n\($0)" }
        ?? event.detail.note
    case .asked(let event): event.detail.words
    case .decided(let event): event.detail.what
    case .taskAdded, .stateChanged, .targetEnded: nil
    }
  }
}
