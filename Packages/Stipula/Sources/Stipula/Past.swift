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
    package var title: String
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

  /// An event that was already taken changes nothing.
  mutating func take(_ event: Event) {
    guard event.seq > lastSeq else { return }
    lastSeq = event.seq
    switch event {
    case .taskAdded(let event): name(event.task, event.detail.title)
    case .taskEdited(let event): name(event.task, event.detail.after.title)
    case .stateChanged(let event):
      guard let task = event.task else { return }
      finished.removeAll { $0.id == task }
      if event.detail.after == .done {
        finished.append(Finished(id: task, title: titles[task] ?? task, at: event.at))
      }
    // What an earlier session said is not what this one does.
    case .claimed(let event): if let task = event.task { notes[task] = nil }
    case .claimEnded(let event): if let task = event.task { notes[task] = nil }
    case .noted(let event):
      guard let task = event.task, event.writer != "developer" else { return }
      notes[task] = Note(words: event.detail.note, at: event.at)
    default: break
    }
  }

  private mutating func name(_ task: String?, _ title: String) {
    guard let task else { return }
    titles[task] = title
    if let index = finished.firstIndex(where: { $0.id == task }) { finished[index].title = title }
  }
}

extension TaskReading {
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
