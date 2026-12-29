internal import Foundation
import Observation

/// What the person sees and does once signed in.
@Observable
package final class Desk {
  package private(set) var asking: [Asking] = []
  package private(set) var allowed: [Connection] = []
  package private(set) var questions: [Question] = []
  package private(set) var projects: [Project] = []
  package private(set) var tasks: [OpenTask] = []
  package private(set) var past = Past()
  /// Nothing is said to be empty before it was read once.
  package private(set) var isRead = false
  /// Why the lists may be out of date.
  package private(set) var unread: Trouble?
  /// The same two for `past`, which may be missing while the rest is there.
  package private(set) var isPastRead = false
  package private(set) var unreadPast: Trouble?
  /// Why something the person did didn't happen, until they have seen it.
  package private(set) var trouble: Trouble?
  /// The same for what is sent from a sheet, told on that sheet.
  package private(set) var unadded: Trouble?
  /// What is under way, so that it isn't asked twice.
  package private(set) var busy: Set<Matter> = []
  private var lastRead = 0
  private var shownRead = 0
  private let server: Server
  private let signedOut: () -> Void

  package enum Matter: Hashable {
    case asking(String)
    case connection(String)
    case question(Int)
    case task(String)
    case adding
  }

  package init(server: Server, signedOut: @escaping () -> Void) {
    self.server = server
    self.signedOut = signedOut
  }

  package var waiting: Int { asking.count + questions.count }
  package func title(of task: String) -> String? {
    tasks.first { $0.task.id == task }?.task.title ?? past.title(of: task)
  }

  /// The open and the finished tasks that have all these words, the last finished first.
  package func find(_ words: String) -> (open: [OpenTask], finished: [Past.Finished]) {
    let words = words.split(whereSeparator: \.isWhitespace)
    guard !words.isEmpty else { return ([], []) }
    func hasAll(_ text: String) -> Bool {
      words.allSatisfy { text.range(of: $0, options: Self.loosely) != nil }
    }
    return (
      tasks.filter { hasAll("\($0.task.id) \($0.task.title)\n\($0.task.words)") },
      past.finished.reversed().filter { hasAll("\($0.id) \($0.title)") }
    )
  }
  private static let loosely: String.CompareOptions = [
    .caseInsensitive, .diacriticInsensitive, .widthInsensitive,
  ]

  package func refresh() async {
    lastRead += 1
    let thisRead = lastRead
    async let connections = server.connections()
    async let questions = server.questions()
    async let projects = server.projects()
    async let tasks = server.tasks()
    do {
      let read = try await (connections, questions, projects, tasks)
      // An older read must not bring back what a newer one saw gone.
      guard !Task.isCancelled, thisRead > shownRead else { return }
      shownRead = thisRead
      (asking, allowed) = read.0
      self.questions = read.1.filter { $0.decision == nil }
      self.projects = read.2
      self.tasks = read.3
      isRead = true
      unread = nil
    } catch {
      // A screen that went away cancels what it asked for, which is no trouble.
      guard !Task.isCancelled, thisRead > shownRead else { return }
      let trouble = error as? Trouble ?? .broken
      if trouble == .signedOut { signedOut() } else { unread = trouble }
      return
    }
    await readPast(thisRead)
  }

  /// Goes on from the last event that is here, so that what was read is kept when the rest fails.
  private func readPast(_ thisRead: Int) async {
    do throws(Trouble) {
      while true {
        let before = past.lastSeq
        let part = try await server.history(after: before)
        guard !Task.isCancelled else { return }
        past.take(part.events)
        if part.isComplete { break }
        // Asking the same again would never end.
        guard past.lastSeq > before else { throw .broken }
      }
      isPastRead = true
      unreadPast = nil
    } catch {
      // A newer read says itself whether it worked.
      guard !Task.isCancelled, thisRead == lastRead else { return }
      if error == .signedOut { signedOut() } else { unreadPast = error }
    }
  }

  package func allow(_ asking: Asking) async {
    await act(.asking(asking.id)) { () throws(Trouble) in try await server.allow(asking) }
  }
  package func refuse(_ asking: Asking) async {
    await act(.asking(asking.id)) { () throws(Trouble) in try await server.refuse(asking) }
  }
  package func end(_ connection: Connection) async {
    await act(.connection(connection.id)) { () throws(Trouble) in try await server.end(connection) }
  }
  @discardableResult
  package func answer(_ question: Question, _ words: String) async -> Bool {
    await act(.question(question.id)) { () throws(Trouble) in
      try await server.answer(question, words)
      // It is answered, whether or not the read after this works. Older reads don't know that.
      questions.removeAll { $0.id == question.id }
      if !questions.contains(where: { $0.task == question.task }),
        let asked = tasks.firstIndex(where: { $0.task.id == question.task })
      {
        tasks[asked].isAsked = false
      }
      shownRead = lastRead
    }
  }
  package func accept(_ task: String) async {
    await act(.task(task)) { () throws(Trouble) in try await server.accept(task) }
  }
  package func drop(_ task: String) async {
    await act(.task(task)) { () throws(Trouble) in try await server.drop(task) }
  }
  package func add(_ project: ProjectInput) async -> Bool {
    await act(.adding) { () throws(Trouble) in try await server.add(project) }
  }
  package func set(_ look: ProjectLook, of project: String) async -> Bool {
    await act(.adding) { () throws(Trouble) in try await server.set(look, of: project) }
  }
  package func addTask(to project: String, title: String, words: String) async -> Bool {
    await act(.adding) { () throws(Trouble) in
      try await server.addTask(to: project, title: title, words: words)
    }
  }
  func read(_ task: String) async throws(Trouble) -> TaskReading {
    do throws(Trouble) {
      return try await server.read(task)
    } catch {
      if error == .signedOut { signedOut() }
      throw error
    }
  }
  package func dismissTrouble() {
    trouble = nil
    unadded = nil
  }

  @discardableResult
  private func act(_ matter: Matter, _ ask: () async throws(Trouble) -> Void) async -> Bool {
    guard busy.insert(matter).inserted else { return false }
    defer { busy.remove(matter) }
    dismissTrouble()
    do throws(Trouble) {
      try await ask()
      await refresh()
      return true
    } catch {
      if error == .signedOut {
        signedOut()
      } else if matter == .adding {
        unadded = error
      } else {
        trouble = error
      }
      // The person is told at once, and then has to see how things stand.
      if error == .changed || error == .unanswered { Task { await refresh() } }
      return false
    }
  }
}
