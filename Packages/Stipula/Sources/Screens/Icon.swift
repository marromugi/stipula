import SwiftUI

/// What an image of the app stands for. The drawn ones may not be given on, so they are not in this
/// repository: scripts/testflight adds them to the app. Without them the system's take their place.
enum Glyph: String, CaseIterable {
  case home, projects, done, search, agent, mac, cloud, branch, words, decision, history
  case question, note, change, add, recommended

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
    case .decision: "pin.fill"
    case .history: "clock.arrow.circlepath"
    case .question: "bubble.left.fill"
    case .note: "note.text"
    case .change: "pencil"
    case .add: "plus"
    case .recommended: "star.fill"
    }
  }

  /// Where a session runs, by the word it uses for itself.
  init(place: String) {
    let place = place.lowercased()
    self = place.contains("mac") ? .mac : place.contains("cloud") ? .cloud : .agent
  }

  #if canImport(UIKit)
    private static let drawn = Dictionary(
      uniqueKeysWithValues: allCases.compactMap { glyph in
        UIImage(named: "glyph-\(glyph.rawValue)", in: .main, with: nil).map { (glyph, $0) }
      })
    fileprivate var drawn: Image? { Self.drawn[self].map(Image.init(uiImage:)) }
  #else
    fileprivate var drawn: Image? { nil }
  #endif
}

extension View {
  /// For an icon in a shape that stays the same size, which it would outgrow with the largest text.
  func keepsInShape() -> some View { dynamicTypeSize(...DynamicTypeSize.xxLarge) }
}

/// Only for the look: what it stands for is said by the words beside it or by its button.
struct Icon: View {
  private let glyph: Glyph
  @ScaledMetric private var size: CGFloat

  init(_ glyph: Glyph, size: CGFloat = 20) {
    self.glyph = glyph
    _size = ScaledMetric(wrappedValue: size, relativeTo: .subheadline)
  }

  var body: some View {
    Group {
      if let drawn = glyph.drawn {
        drawn.renderingMode(.template).resizable()
      } else {
        Image(systemName: glyph.systemName).resizable()
      }
    }
    .scaledToFit()
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}
