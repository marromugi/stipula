import Screens
import SwiftUI

@main
struct StipulaApp: App {
  private let host = Bundle.main.object(forInfoDictionaryKey: "StipulaHost") as? String

  var body: some Scene {
    WindowGroup { RootView(host: host ?? "") }
  }
}
