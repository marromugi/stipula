import Stipula

extension Event {
  var seq: Int {
    switch self {
    case .projectAdded(let event): event.seq
    case .taskAdded(let event): event.seq
    case .taskEdited(let event): event.seq
    case .stateChanged(let event): event.seq
    case .claimed(let event): event.seq
    case .moved(let event): event.seq
    case .overlapped(let event): event.seq
    case .waitAdded(let event): event.seq
    case .targetEnded(let event): event.seq
    case .waitRemoved(let event): event.seq
    case .claimEnded(let event): event.seq
    case .noted(let event): event.seq
    case .asked(let event): event.seq
    case .decided(let event): event.seq
    }
  }
  var at: Int64 {
    switch self {
    case .projectAdded(let event): event.at
    case .taskAdded(let event): event.at
    case .taskEdited(let event): event.at
    case .stateChanged(let event): event.at
    case .claimed(let event): event.at
    case .moved(let event): event.at
    case .overlapped(let event): event.at
    case .waitAdded(let event): event.at
    case .targetEnded(let event): event.at
    case .waitRemoved(let event): event.at
    case .claimEnded(let event): event.at
    case .noted(let event): event.at
    case .asked(let event): event.at
    case .decided(let event): event.at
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
        ? words("\(event.detail.onTask) is done") : words("\(event.detail.onTask) was dropped")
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
