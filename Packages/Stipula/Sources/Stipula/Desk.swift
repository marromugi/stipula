import Observation

/// What the person sees and does once signed in.
@Observable
package final class Desk {
  package private(set) var asking: [Asking] = []
  package private(set) var allowed: [Connection] = []
  package private(set) var questions: [Question] = []
  package private(set) var projects: [Project] = []
  package private(set) var tasks: [OpenTask] = []
  /// Nothing is said to be empty before it was read once.
  package private(set) var isRead = false
  /// Why the lists may be out of date.
  package private(set) var unread: Trouble?
  /// Why something the person did didn't happen, until they have seen it.
  package private(set) var trouble: Trouble?
  /// What is under way, so that it isn't asked twice.
  package private(set) var busy: Set<Matter> = []
  private var newestRead = 0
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
  package func title(of task: String) -> String? { tasks.first { $0.task.id == task }?.task.title }

  package func refresh() async {
    newestRead += 1
    let thisRead = newestRead
    async let connections = server.connections()
    async let questions = server.questions()
    async let projects = server.projects()
    async let tasks = server.tasks()
    do {
      let read = try await (connections, questions, projects, tasks)
      // An older read must not bring back what a newer one saw gone.
      guard !Task.isCancelled, thisRead == newestRead else { return }
      (asking, allowed) = read.0
      self.questions = read.1.filter { $0.decision == nil }
      self.projects = read.2
      self.tasks = read.3
      isRead = true
      unread = nil
    } catch {
      // A screen that went away cancels what it asked for, which is no trouble.
      guard !Task.isCancelled, thisRead == newestRead else { return }
      let trouble = error as? Trouble ?? .broken
      if trouble == .signedOut { signedOut() } else { unread = trouble }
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
    }
  }
  package func accept(_ task: String) async {
    await act(.task(task)) { () throws(Trouble) in try await server.accept(task) }
  }
  package func drop(_ task: String) async {
    await act(.task(task)) { () throws(Trouble) in try await server.drop(task) }
  }
  package func add(_ project: Project) async -> Bool {
    await act(.adding) { () throws(Trouble) in try await server.add(project) }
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
  package func dismissTrouble() { trouble = nil }

  @discardableResult
  private func act(_ matter: Matter, _ ask: () async throws(Trouble) -> Void) async -> Bool {
    guard busy.insert(matter).inserted else { return false }
    defer { busy.remove(matter) }
    do throws(Trouble) {
      try await ask()
      await refresh()
      return true
    } catch {
      // The person is told that the screen shows how things stand now.
      if error == .changed { await refresh() }
      if error == .signedOut { signedOut() } else { trouble = error }
      return false
    }
  }
}
