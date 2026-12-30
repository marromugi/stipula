package import Foundation
import HTTPTypes
import OpenAPIRuntime
import OpenAPIURLSession
package import ServerAPI

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

package typealias Question = Components.Schemas.Question
package typealias Asking = Components.Schemas.Asking
package typealias Holder = Components.Schemas.Holder
package typealias Connection = Components.Schemas.Connection
package typealias Project = Components.Schemas.Project
package typealias ProjectInput = Components.Schemas.ProjectInput
package typealias ProjectLook = Components.Schemas.ProjectLook
package typealias Kind = Components.Schemas.Kind
package typealias OpenTask = Components.Schemas.OpenTask
package typealias TaskReading = Components.Schemas.TaskReading
package typealias Agreement = Components.Schemas.Agreement
package typealias Decision = Components.Schemas.Decision
package typealias Wait = Components.Schemas.Wait
package typealias Event = Components.Schemas.Event
package typealias DecidedEvent = Components.Schemas.DecidedEvent

/// Why something asked of the server didn't happen, by what the person can do about it.
package nonisolated enum Trouble: Error, Equatable {
  case offline
  /// It may have reached the server all the same.
  case unanswered
  case signedOut
  /// The server lets one person in, and Apple says this is another. The value is who.
  case notYours(String)
  /// What was on the screen is no longer so.
  case changed
  /// Another project has this id.
  case taken
  /// The server does not take what was written.
  case invalid
  case broken
}

/// What the app asks of the server. Every failure is a `Trouble`.
package struct Server {
  private let address: URL
  private let transport: any ClientTransport
  private let client: Client

  package init(at address: URL) {
    let settings = URLSessionConfiguration.ephemeral
    settings.timeoutIntervalForRequest = 20
    self.init(
      at: address,
      over: URLSessionTransport(configuration: .init(session: .init(configuration: settings))))
  }
  init(at address: URL, over transport: any ClientTransport, token: String? = nil) {
    self.address = address
    self.transport = transport
    client = Client(
      serverURL: address, transport: transport,
      middlewares: [SaysWhatWentWrong(), SignsRequests(token: token)])
  }
  /// The same server, asked by the person this token is for.
  package func signed(with token: String) -> Server {
    Server(at: address, over: transport, token: token)
  }

  func signIn(identityToken: String, nonce: String) async throws(Trouble) -> String {
    try await asked {
      try await client.signIn(body: .json(.init(identityToken: identityToken, nonce: nonce))).ok
        .body.json.token
    }
  }
  func questions() async throws(Trouble) -> [Question] {
    try await asked { try await client.listQuestions().ok.body.json.questions }
  }
  /// `standing` is the decision that already answers it on the screen, if any.
  func answer(_ question: Question, _ words: String) async throws(Trouble) {
    try await changing {
      _ = try await client.answerQuestion(
        path: .init(question: question.id),
        body: .json(.init(what: words, standing: question.decision))
      ).ok
    }
  }
  func connections() async throws(Trouble) -> (asking: [Asking], allowed: [Connection]) {
    try await asked {
      let connections = try await client.listConnections().ok.body.json
      return (connections.asking, connections.allowed)
    }
  }
  func allow(_ asking: Asking) async throws(Trouble) {
    try await changing {
      _ = try await client.allowConnection(path: .init(connection: asking.id)).noContent
    }
  }
  func refuse(_ asking: Asking) async throws(Trouble) {
    try await changing {
      _ = try await client.refuseConnection(path: .init(connection: asking.id)).noContent
    }
  }
  func end(_ connection: Connection) async throws(Trouble) {
    try await changing {
      _ = try await client.endConnection(path: .init(connection: connection.id)).noContent
    }
  }
  func projects() async throws(Trouble) -> [Project] {
    try await asked { try await client.listProjects().ok.body.json.projects }
  }
  func add(_ project: ProjectInput) async throws(Trouble) {
    try await changing { _ = try await client.addProject(body: .json(project)).noContent }
  }
  func set(_ look: ProjectLook, of project: String) async throws(Trouble) {
    try await changing {
      _ = try await client.setProjectLook(path: .init(project: project), body: .json(look))
        .noContent
    }
  }
  func tasks() async throws(Trouble) -> [OpenTask] {
    try await asked { try await client.listTasks().ok.body.json.tasks }
  }
  /// What happened after the event `seq`, the oldest first, as much as the server gives at once.
  func history(after seq: Int) async throws(Trouble) -> (events: [Event], isComplete: Bool) {
    try await asked {
      let part = try await client.readHistory(query: .init(after: seq)).ok.body.json
      return (part.events, part.isComplete)
    }
  }
  func addTask(to project: String, title: String, words: String) async throws(Trouble) {
    try await changing {
      _ = try await client.addTask(body: .json(.init(project: project, title: title, words: words)))
        .created
    }
  }
  func read(_ task: String) async throws(Trouble) -> TaskReading {
    try await asked { try await client.readTask(path: .init(task: task)).ok.body.json }
  }
  func accept(_ task: String) async throws(Trouble) {
    try await changing { _ = try await client.acceptTask(path: .init(task: task)).noContent }
  }
  func drop(_ task: String) async throws(Trouble) {
    try await changing { _ = try await client.dropTask(path: .init(task: task)).noContent }
  }

  /// Asks for a change, which may have been made though no answer came back.
  private func changing(_ ask: () async throws -> Void) async throws(Trouble) {
    try await asked(whenLost: .unanswered, ask)
  }
  private func asked<Answer>(
    whenLost lost: Trouble = .offline, _ ask: () async throws -> Answer
  ) async throws(Trouble) -> Answer {
    do {
      return try await ask()
    } catch {
      let failed = error as? ClientError
      let cause = failed?.underlyingError ?? error
      if let trouble = cause as? Trouble { throw trouble }
      if let error = cause as? URLError { throw error.neverArrived ? .offline : lost }
      if cause is CancellationError { throw lost }
      // The whole ClientError would hold what was sent, the token of a sign-in included.
      log("The answer to \(failed?.operationID ?? "a request") could not be read", cause)
      throw .broken
    }
  }
}

extension URLError {
  fileprivate nonisolated var neverArrived: Bool {
    switch code {
    case .notConnectedToInternet, .dataNotAllowed, .cannotFindHost, .cannotConnectToHost,
      .dnsLookupFailed, .secureConnectionFailed:
      true
    default: false
    }
  }
}

/// Turns every answer that is not a success into the `Trouble` it is.
private nonisolated struct SaysWhatWentWrong: ClientMiddleware {
  /// `person` comes with `notYours` alone.
  private struct Problem: Decodable {
    let code: String
    let person: String?
  }

  func intercept(
    _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String,
    next:
      @concurrent @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
  ) async throws -> (HTTPResponse, HTTPBody?) {
    let (response, answer) = try await next(request, body, baseURL)
    guard response.status.kind != .successful else { return (response, answer) }
    let data = try await Data(collecting: answer ?? HTTPBody(), upTo: 10_000)
    let problem: Problem
    do {
      problem = try JSONDecoder().decode(Problem.self, from: data)
    } catch {
      log("\(operationID) answered \(response.status.code) with no reason", error)
      throw Trouble.broken
    }
    switch (problem.code, problem.person) {
    case ("signedOut", _): throw Trouble.signedOut
    case ("notYours", let person?): throw Trouble.notYours(person)
    case ("taken", _): throw Trouble.taken
    case ("invalid", _): throw Trouble.invalid
    case ("notFound", _), ("over", _), ("changedSince", _), ("notProposed", _):
      throw Trouble.changed
    default:
      log("\(operationID) answered \(response.status.code) \(problem.code)")
      throw Trouble.broken
    }
  }
}

private nonisolated struct SignsRequests: ClientMiddleware {
  let token: String?

  func intercept(
    _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String,
    next:
      @concurrent @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
  ) async throws -> (HTTPResponse, HTTPBody?) {
    var request = request
    if let token { request.headerFields[.authorization] = "Bearer \(token)" }
    return try await next(request, body, baseURL)
  }
}
