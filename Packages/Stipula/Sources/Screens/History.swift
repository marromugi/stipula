import Stipula
import SwiftUI

/// All that happened, from the last thing to the first.
struct HistoryList: View {
  let events: [Event]

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(events, id: \.seq) { event in
        if event.seq != events.first?.seq { Divider().padding(.leading, 22) }
        EventRow(event: event)
      }
    }
  }
}

/// What was said or done, and under it what kind of thing that is, and when.
private struct EventRow: View {
  let event: Event

  var body: some View {
    let time = Date(milliseconds: event.at).stamp
    HStack(alignment: .firstTextBaseline, spacing: 14) {
      Circle().fill(event.paint.map(AnyShapeStyle.init) ?? AnyShapeStyle(Quiet()))
        .frame(width: 8, height: 8)
      VStack(alignment: .leading, spacing: 3) {
        Group {
          if let written = event.written {
            MarkdownText(text: written).lineSpacing(4).textSelection(.enabled)
          } else {
            Text(event.detail ?? event.title)
          }
        }
        .letters(.row)
        Text(verbatim: event.detail == nil ? time : "\(event.title) · \(time)")
          .letters(.caption).foregroundStyle(Quiet())
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.vertical, 12)
    // As one element, links in what was written could not be opened one by one.
    .accessibilityElement(children: event.written == nil ? .combine : .contain)
  }
}

extension Event {
  fileprivate var paint: Paint? {
    switch self {
    case .asked: .waiting
    case .decided: .decided
    case .claimed: .working
    case .stateChanged(let event): event.detail.after == .done ? .finished : nil
    default: nil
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
      case .ready: words("Accepted")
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
    case .noted(let event): event.detail.note
    case .asked(let event): event.detail.words
    case .decided(let event): event.detail.what
    case .taskAdded, .stateChanged, .targetEnded: nil
    }
  }
}
