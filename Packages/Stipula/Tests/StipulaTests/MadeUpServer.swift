import Foundation
import HTTPTypes
import OpenAPIRuntime
import Synchronization

@testable import Stipula

/// Answers what a test says it answers, and remembers what was asked of it.
final nonisolated class MadeUpServer: ClientTransport {
  struct Asked: Equatable {
    var line: String
    var authorization: String?
    var body: String
  }
  private let answers: Mutex<[String: (Int, String)]>
  private let heard = Mutex<[Asked]>([])
  var asked: [Asked] { heard.withLock { $0 } }
  var changes: [String] { asked.map(\.line).filter { !$0.hasPrefix("GET") } }

  init(_ answers: [String: (Int, String)] = [:]) {
    let empty = [
      "GET /v1/connections": (200, #"{"asking":[],"allowed":[]}"#),
      "GET /v1/questions": (200, #"{"questions":[]}"#),
      "GET /v1/projects": (200, #"{"projects":[]}"#),
      "GET /v1/tasks": (200, #"{"tasks":[]}"#),
    ]
    self.answers = Mutex(empty.merging(answers) { $1 })
  }
  func answer(_ line: String, _ status: Int, _ body: String = "") {
    answers.withLock { $0[line] = (status, body) }
  }

  func send(
    _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
  ) async throws -> (HTTPResponse, HTTPBody?) {
    let line = "\(request.method.rawValue) \(request.path ?? "")"
    var sent = ""
    if let body { sent = try await String(collecting: body, upTo: 100_000) }
    heard.withLock {
      $0.append(Asked(line: line, authorization: request.headerFields[.authorization], body: sent))
    }
    guard let (status, text) = answers.withLock({ $0[line] }) else {
      throw URLError(.notConnectedToInternet)
    }
    var fields = HTTPFields()
    if !text.isEmpty { fields[.contentType] = "application/json" }
    return (HTTPResponse(status: .init(code: status), headerFields: fields), HTTPBody(text))
  }

  @MainActor var server: Server {
    guard let address = URL(string: "https://stipula.example.com") else {
      preconditionFailure("a URL")
    }
    return Server(at: address, over: self, token: { "a token" })
  }
}
