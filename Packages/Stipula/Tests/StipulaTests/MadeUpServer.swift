import Foundation
import HTTPTypes
import OpenAPIRuntime
import Synchronization
import Testing

@testable import Stipula

/// Answers what a test says it answers, when the test lets it, and remembers what was asked of it.
final nonisolated class MadeUpServer: ClientTransport {
  struct Asked: Equatable {
    var line: String
    var authorization: String?
    var body: String
  }
  private let answers: Mutex<[String: (Int, String)]>
  private let heard = Mutex<[Asked]>([])
  private let failures = Mutex<[String: URLError.Code]>([:])
  private let holding = Mutex<Set<String>>([])
  private let held = Mutex<[String: CheckedContinuation<Void, Never>]>([:])
  var asked: [Asked] { heard.withLock { $0 } }
  var changes: [String] { asked.map(\.line).filter { !$0.hasPrefix("GET") } }

  init(_ answers: [String: (Int, String)] = [:]) {
    let empty = [
      "GET /v1/connections": (200, #"{"asking":[],"allowed":[]}"#),
      "GET /v1/questions": (200, #"{"questions":[]}"#),
      "GET /v1/projects": (200, #"{"projects":[]}"#),
      "GET /v1/tasks": (200, #"{"tasks":[]}"#),
      "GET /v1/history?after=0": (200, #"{"events":[],"isComplete":true}"#),
    ]
    self.answers = Mutex(empty.merging(answers) { $1 })
  }
  func answer(_ line: String, _ status: Int, _ body: String = "") {
    answers.withLock { $0[line] = (status, body) }
  }
  func fail(_ line: String, _ code: URLError.Code = .notConnectedToInternet) {
    answers.withLock { $0[line] = nil }
    failures.withLock { $0[line] = code }
  }
  /// The next answer to this waits until it is let go, and is what it was when it was asked for.
  func hold(_ line: String) { holding.withLock { _ = $0.insert(line) } }
  func isHolding(_ line: String) -> Bool { held.withLock { $0[line] != nil } }
  func letGo(_ line: String) { held.withLock { $0.removeValue(forKey: line) }?.resume() }

  func send(
    _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
  ) async throws -> (HTTPResponse, HTTPBody?) {
    let line = "\(request.method.rawValue) \(request.path ?? "")"
    var sent = ""
    if let body { sent = try await String(collecting: body, upTo: 100_000) }
    heard.withLock {
      $0.append(Asked(line: line, authorization: request.headerFields[.authorization], body: sent))
    }
    let answer = answers.withLock { $0[line] }
    if holding.withLock({ $0.remove(line) }) != nil {
      await withCheckedContinuation { waiting in held.withLock { $0[line] = waiting } }
    }
    guard let (status, text) = answer else {
      throw URLError(failures.withLock { $0[line] } ?? .notConnectedToInternet)
    }
    var fields = HTTPFields()
    if !text.isEmpty { fields[.contentType] = "application/json" }
    return (HTTPResponse(status: .init(code: status), headerFields: fields), HTTPBody(text))
  }

  @MainActor var server: Server {
    guard let address = URL(string: "https://stipula.example.com") else {
      preconditionFailure("a URL")
    }
    return Server(at: address, over: self)
  }
}

/// Waits for something another task is about to do.
@MainActor func until(_ isSo: () -> Bool) async throws {
  for _ in 0..<2000 {
    if isSo() { return }
    try await Task.sleep(for: .milliseconds(1))
  }
  Issue.record("it never came to be")
}
