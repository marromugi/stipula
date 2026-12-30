import SwiftUI

/// What an image of the app stands for. The drawn ones may not be given on, so they are not in this
/// repository: scripts/testflight adds them to the app. Without them the system's take their place.
enum Glyph: String, CaseIterable {
  case home, projects, done, search, agent, mac, cloud, branch, words, agreement, decision
  case history, add, change, polish, recommended
  case note, bell, question, permission, start, stop, wait, warning, dropped

  fileprivate var systemName: String {
    switch self {
    case .home: "house.fill"
    case .projects: "archivebox.fill"
    case .done: "checkmark.circle.fill"
    case .search: "magnifyingglass"
    case .agent: "cpu.fill"
    case .mac: "laptopcomputer"
    case .cloud: "cloud.fill"
    case .branch: "arrow.triangle.branch"
    case .words: "doc.text.fill"
    case .agreement: "checkmark.bubble.fill"
    case .decision: "pin.fill"
    case .history: "clock.arrow.circlepath"
    case .add: "plus"
    case .change: "pencil"
    case .polish: "drop.fill"
    case .recommended: "star.fill"
    case .note: "note.text"
    case .bell: "bell.fill"
    case .question: "questionmark.circle.fill"
    case .permission: "checkmark.shield.fill"
    case .start: "play.fill"
    case .stop: "pause.fill"
    case .wait: "hourglass"
    case .warning: "exclamationmark.triangle.fill"
    case .dropped: "xmark"
    }
  }

  /// Where a session runs, by the word it uses for itself.
  init(place: String) {
    let place = place.lowercased()
    self = place.contains("mac") ? .mac : place.contains("cloud") ? .cloud : .agent
  }
}

/// The drawn images, each looked for once.
@MainActor private enum Drawn {
  #if canImport(UIKit)
    private static var found: [String: UIImage?] = [:]

    static func image(_ name: String) -> Image? {
      let image = found[name] ?? UIImage(named: name, in: .main, with: nil)
      found[name] = .some(image)
      return image.map(Image.init(uiImage:))
    }
  #else
    static func image(_ name: String) -> Image? { nil }
  #endif
}

extension View {
  /// For an icon in a shape that stays the same size, which it would outgrow with the largest text.
  func keepsInShape() -> some View { dynamicTypeSize(...DynamicTypeSize.xxLarge) }
}

/// Only for the look: what it stands for is said by the words beside it or by its button.
struct Icon: View {
  private let name: String
  private let systemName: String
  @ScaledMetric private var size: CGFloat

  init(_ glyph: Glyph, size: CGFloat = 20) {
    self.init("glyph-\(glyph.rawValue)", or: glyph.systemName, size)
  }
  init(_ mark: Mark, size: CGFloat) {
    self.init("mark-\(mark.id)", or: mark.systemName, size)
  }
  private init(_ name: String, or systemName: String, _ size: CGFloat) {
    self.name = name
    self.systemName = systemName
    _size = ScaledMetric(wrappedValue: size, relativeTo: .subheadline)
  }

  var body: some View {
    Group {
      if let drawn = Drawn.image(name) {
        drawn.renderingMode(.template).resizable()
      } else {
        Image(systemName: systemName).resizable()
      }
    }
    .scaledToFit()
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}
