import Stipula
import SwiftUI

/// All that happened, on one line from the last thing to the first.
struct HistoryList: View {
  let events: [Event]

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(events, id: \.seq) { event in
        EventRow(event: event, time: Date(milliseconds: event.at).stamp)
          .padding(.bottom, 20)
          .background(alignment: .topLeading) {
            if event.seq != events.last?.seq {
              Rectangle().fill(.primary.opacity(0.2)).frame(width: 1)
                .padding(.top, 38).padding(.bottom, 4).padding(.leading, 16)
            }
          }
      }
    }
  }
}

/// What was said or done, and under it what kind of thing that is.
struct EventRow: View {
  let event: Event
  let time: String

  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      Icon(event.glyph, size: 17).keepsInShape()
        .foregroundStyle(event.meaning.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
        .frame(width: 33, height: 33)
        .background(
          event.meaning.map { AnyShapeStyle($0.opacity(0.18)) }
            ?? AnyShapeStyle(.primary.opacity(0.1)), in: .circle)
      VStack(alignment: .leading, spacing: 1) {
        Text(event.detail ?? event.title).font(.subheadline.weight(.semibold))
        Text(verbatim: event.detail == nil ? time : "\(event.title) · \(time)")
          .font(.caption).foregroundStyle(Quiet())
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }
}

extension Event {
  var glyph: Glyph {
    switch self {
    case .projectAdded: .projects
    case .taskAdded, .waitAdded: .add
    case .taskEdited: .change
    case .stateChanged(let event): event.detail.after == .done ? .done : .change
    case .claimed(let event): event.detail.branch == nil ? .agent : .branch
    case .moved, .overlapped: .branch
    case .targetEnded, .waitRemoved: .change
    case .claimEnded: .agent
    case .noted: .note
    case .asked: .question
    case .decided: .decision
    }
  }
  var meaning: Meaning? {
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
