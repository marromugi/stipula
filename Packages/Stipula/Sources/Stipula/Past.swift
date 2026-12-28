extension Event {
  package var seq: Int {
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
  package var at: Int64 {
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
}

/// What the events so far say of the tasks, beyond how the open ones stand now.
package struct Past {
  package struct Finished: Equatable, Identifiable {
    package let id: String
    package let title: String
    package let at: Int64
  }
  package struct Note: Equatable {
    package let words: String
    package let at: Int64
  }

  /// The oldest first.
  package private(set) var finished: [Finished] = []
  /// The last thing the session at work on a task said of it.
  package private(set) var notes: [String: Note] = [:]
  private(set) var lastSeq = 0
  private var titles: [String: String] = [:]
  /// When each finished task was finished, and by which event.
  private var ends: [String: (seq: Int, at: Int64)] = [:]

  /// The last title of a task, whether or not it is still open.
  func title(of task: String) -> String? { titles[task] }

  /// Events that were already taken change nothing.
  mutating func take(_ events: [Event]) {
    guard let last = events.last, last.seq > lastSeq else { return }
    for event in events { take(event) }
    finished = ends.sorted { $0.value.seq < $1.value.seq }.map {
      Finished(id: $0.key, title: titles[$0.key] ?? $0.key, at: $0.value.at)
    }
  }
  private mutating func take(_ event: Event) {
    guard event.seq > lastSeq else { return }
    lastSeq = event.seq
    switch event {
    case .taskAdded(let event): if let task = event.task { titles[task] = event.detail.title }
    case .taskEdited(let event):
      if let task = event.task { titles[task] = event.detail.after.title }
    case .stateChanged(let event):
      guard let task = event.task else { return }
      ends[task] = event.detail.after == .done ? (event.seq, event.at) : nil
    // What an earlier session said is not what this one does.
    case .claimed(let event): if let task = event.task { notes[task] = nil }
    case .claimEnded(let event): if let task = event.task { notes[task] = nil }
    case .noted(let event):
      guard let task = event.task, event.writer != "developer" else { return }
      notes[task] = Note(words: event.detail.note, at: event.at)
    default: break
    }
  }
}

extension TaskReading {
  /// The last thing the session at work on it said, from its own history, which is always read whole.
  package var note: Past.Note? {
    var past = Past()
    past.take(history)
    return past.notes[task.id]
  }

  /// What its sessions decided and noted after the event `seq`, the newest first.
  package func news(after seq: Int) -> [Event] {
    let standing = Set(decisions.map(\.id))
    return history.reversed().filter { event in
      guard event.seq > seq else { return false }
      return switch event {
      case .noted(let event): event.writer != "developer"
      case .decided(let event):
        event.writer != "developer" && standing.contains(event.detail.decision)
      default: false
      }
    }
  }
}
