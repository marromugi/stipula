import Foundation
import Stipula

/// The words of the app, in the person's language. scripts/check-words sees that each has a translation.
nonisolated func words(_ key: String.LocalizationValue) -> String {
  String(localized: key, bundle: .module)
}

extension Trouble {
  var title: String {
    switch self {
    case .offline: words("Couldn’t reach the server")
    case .unanswered: words("No answer from the server")
    case .signedOut: words("Sign in again")
    case .notYours: words("This server is for someone else")
    case .changed: words("It has changed since")
    case .taken: words("This ID is in use")
    case .invalid: words("The server didn’t take it")
    case .broken: words("Something went wrong")
    }
  }
  var advice: String {
    switch self {
    case .offline: words("Check the connection and try again.")
    case .unanswered:
      words("It may have arrived. See whether it did before you send it again.")
    case .signedOut: words("You were signed out.")
    case .notYours: words("Copy your Apple user ID and set it as DEVELOPER_APPLE_ID to be let in.")
    case .changed: words("The screen now shows how things stand. Look again before you go on.")
    case .taken: words("Choose another ID for the project.")
    case .invalid: words("It may be too long. Shorten it and try again.")
    case .broken: words("Try again in a while.")
    }
  }
}

extension Date {
  init(milliseconds: Int64) { self.init(timeIntervalSince1970: Double(milliseconds) / 1000) }
  /// "5 minutes ago", in the person's language.
  var ago: String { formatted(.relative(presentation: .named)) }
  /// The time, under its day unless that is today.
  var stamp: String {
    let time = formatted(date: .omitted, time: .shortened)
    return Calendar.current.isDateInToday(self)
      ? time : formatted(.dateTime.month(.defaultDigits).day()) + "\n" + time
  }
}
