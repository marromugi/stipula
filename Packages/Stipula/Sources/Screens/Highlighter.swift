import Foundation
import JavaScriptCore
import OSLog
import Stipula

/// Tells the parts of a code apart with highlight.js, away from the main actor.
actor Highlighter {
  @MainActor static let shared = Highlighter(
    script: Bundle.module.url(forResource: "highlight.min", withExtension: "js"))

  private let script: URL?

  /// Read at the first code that names its language, and kept.
  private lazy var library: JSValue? = load()

  private init(script: URL?) { self.script = script }

  /// Nil for a language that it doesn't know.
  func tokens(of code: String, in language: String) -> [Token]? {
    guard let library,
      library.invokeMethod("getLanguage", withArguments: [language])?.isObject == true
    else { return nil }
    let options: [String: Any] = ["language": language, "ignoreIllegals": true]
    let result = library.invokeMethod("highlight", withArguments: [code, options])
    guard let html = result?.forProperty("value"), html.isString else { return nil }
    return Token.read(html.toString(), of: code)
  }

  private func load() -> JSValue? {
    let log = Logger(subsystem: "com.marromugi.stipula", category: "highlighter")
    guard let script, let context = JSContext() else {
      preconditionFailure("highlight.min.js is built into the app")
    }
    context.exceptionHandler = { _, thrown in
      log.error("highlight.js: \(thrown?.toString() ?? "", privacy: .private)")
    }
    do {
      context.evaluateScript(try String(contentsOf: script, encoding: .utf8))
    } catch {
      preconditionFailure("highlight.min.js is built into the app: \(error)")
    }
    return context.objectForKeyedSubscript("hljs")
  }
}
