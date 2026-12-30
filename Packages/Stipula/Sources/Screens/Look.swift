import Stipula
import SwiftUI

/// How large letters are. What matters more is larger, or darker. Only the title of a task and the
/// headings in what was written are semibold, to be found at a glance.
enum Letters: CGFloat {
  case title = 18
  case question = 16
  case heading = 15
  case row = 14
  case label = 13
  case caption = 12
}

private struct Lettered: ViewModifier {
  let letters: Letters
  @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0

  func body(content: Content) -> some View {
    content.font(.system(size: letters.rawValue * scale))
  }
}

extension View {
  func letters(_ letters: Letters) -> some View { modifier(Lettered(letters: letters)) }
}

extension Color {
  /// Every one is read at 4.5 to 1 or more on code over the mist, but for
  /// a few spots while the mist is lit. None is near a `Tone`.
  static func code(_ kind: Token.Kind, isDark: Bool) -> Color? {
    switch kind {
    case .plain: nil
    case .comment: isDark ? Color(white: 0.8) : Color(white: 0.31)
    case .keyword:
      isDark ? Color(red: 1, green: 0.67, blue: 0.79) : Color(red: 0.63, green: 0.05, blue: 0.3)
    case .name:
      isDark ? Color(red: 0.81, green: 0.72, blue: 1) : Color(red: 0.35, green: 0.2, blue: 0.69)
    case .string:
      isDark ? Color(red: 0.56, green: 0.88, blue: 0.66) : Color(red: 0.07, green: 0.36, blue: 0.22)
    case .value:
      isDark ? Color(red: 0.55, green: 0.8, blue: 1) : Color(red: 0.03, green: 0.31, blue: 0.56)
    }
  }
}

struct Paint: ShapeStyle {
  private let light: Color
  private let dark: Color

  /// Each as 0xRRGGBB.
  init(light: Int, dark: Int) {
    let color = { (hex: Int) in
      let part = { (shift: Int) in Double(hex >> shift & 0xFF) / 255 }
      return Color(red: part(16), green: part(8), blue: part(0))
    }
    self.light = color(light)
    self.dark = color(dark)
  }

  func resolve(in environment: EnvironmentValues) -> Color {
    environment.colorScheme == .dark ? dark : light
  }
}

/// These mean one thing everywhere. Beside them only projects and kinds of work have a color.
extension Paint {
  static let waiting = Paint(light: 0xF5590A, dark: 0xFF8A3D)
  static let working = Paint(light: 0x0A73FF, dark: 0x4DA6FF)
  static let proposed = Paint(light: 0xD9267D, dark: 0xFF7AB8)
  static let finished = Paint(light: 0x0D9E45, dark: 0x33E06B)
  static let decided = Paint(light: 0x9433F0, dark: 0xC791FF)
  static let allowed = Paint(light: 0x08796B, dark: 0x35D9C0)
}

/// What the main button is filled with, or what is written on it. On glass `.primary` and
/// `.background` turn gray, as if the button were off.
struct Ink: ShapeStyle {
  var isOnButton = false

  func resolve(in environment: EnvironmentValues) -> Color {
    (environment.colorScheme == .dark) == isOnButton ? .black : .white
  }
}

/// For words that matter less. On glass `.secondary` is too faint to read.
struct Quiet: ShapeStyle {
  func resolve(in environment: EnvironmentValues) -> Color {
    Color(white: environment.colorScheme == .dark ? 0.83 : 0.28)
  }
}

/// How a task stands, as a dot beside the word for it.
struct Dot: View {
  let meaning: Paint?

  var body: some View {
    Group {
      if let meaning {
        Circle().fill(meaning)
      } else {
        Circle().strokeBorder(.secondary, lineWidth: 1.5)
      }
    }
    .frame(width: 8, height: 8)
    .accessibilityHidden(true)
  }
}

/// What a screen is about, as the color its mist is lit in.
enum Tone {
  case working, waiting, proposed, finished, none

  fileprivate func light(isDark: Bool) -> Light {
    switch self {
    case .working: Light(0.18, 0.48, 1, isDark: isDark)
    case .waiting: Light(1, 0.42, 0.17, isDark: isDark)
    case .proposed: Light(1, 0.31, 0.6, isDark: isDark)
    case .finished: Light(0.12, 0.75, 0.38, isDark: isDark)
    case .none: Light(0.5, 0.5, 0.5, heat: 0)
    }
  }
}

/// A color and how strong it is, which go over into another together.
private struct Light: Animatable, Equatable {
  var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>>

  init(_ red: Double, _ green: Double, _ blue: Double, heat: Double) {
    animatableData = .init(.init(red, green), .init(blue, heat))
  }
  init(_ red: Double, _ green: Double, _ blue: Double, isDark: Bool) {
    self.init(red, green, blue, heat: isDark ? 0.8 : 0.5)
  }

  var heat: Double { animatableData.second.second }
  var color: Color {
    Color(
      red: animatableData.first.first, green: animatableData.first.second,
      blue: animatableData.second.first)
  }
}

/// Slow mist behind a screen.
private struct Backdrop: View {
  let tone: Tone
  let isBehindWords: Bool
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @Environment(\.scenePhase) private var scenePhase
  @State private var savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled

  /// One clock for all screens, so that the mist goes on where the last one showed it.
  private static let start = Date.now

  private var isDark: Bool { colorScheme == .dark }
  private var isStill: Bool { reducesMotion || savesPower || scenePhase != .active }

  var body: some View {
    GeometryReader { place in
      TimelineView(.animation(minimumInterval: 1 / 15, paused: isStill)) { time in
        Mist(
          size: place.size, seconds: time.date.timeIntervalSince(Self.start),
          light: tone.light(isDark: isDark), isDark: isDark)
      }
      .animation(.easeInOut(duration: 1.2), value: tone)
    }
    // Thin where the lists are, so that it doesn't show between their lines, and thinner still
    // where words lie right on it.
    .mask {
      LinearGradient(
        stops: isBehindWords
          ? [
            .init(color: .black, location: 0.17), .init(color: .black.opacity(0.2), location: 0.33),
            .init(color: .black.opacity(0.1), location: 1),
          ]
          : [
            .init(color: .black, location: 0.3), .init(color: .black.opacity(0.3), location: 0.62),
            .init(color: .black.opacity(0.14), location: 1),
          ], startPoint: .top, endPoint: .bottom)
    }
    .background(isDark ? .black : .white)
    .ignoresSafeArea()
    .accessibilityHidden(true)
    .onReceive(
      NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
        .receive(on: RunLoop.main)
    ) { _ in
      savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
  }
}

private struct Mist: View, Animatable {
  let size: CGSize
  let seconds: TimeInterval
  var light: Light
  let isDark: Bool

  var animatableData: Light.AnimatableData {
    get { light.animatableData }
    set { light.animatableData = newValue }
  }

  var body: some View {
    Rectangle()
      .fill(isDark ? .black : .white)
      .colorEffect(
        ShaderLibrary.bundle(.module).mist(
          .float2(size), .float(seconds), .float(isDark ? 0.26 : 0.16), .float(light.heat),
          .color(isDark ? .white : .black), .color(light.color)))
  }
}

extension View {
  func mistBehind(_ tone: Tone, isBehindWords: Bool = false) -> some View {
    scrollContentBackground(.hidden)
      .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
      .background { Backdrop(tone: tone, isBehindWords: isBehindWords) }
  }
}

/// What a card is made of. Hardly anything shows through, so that small letters are read easily.
struct Paper: ShapeStyle {
  func resolve(in environment: EnvironmentValues) -> Color {
    environment.colorScheme == .dark
      ? Color(red: 0.094, green: 0.094, blue: 0.106, opacity: 0.94) : Color(white: 1, opacity: 0.96)
  }
}

extension View {
  /// What things to read or to press stand on.
  func card() -> some View {
    let shape = RoundedRectangle(cornerRadius: 28)
    return background(Paper(), in: shape)
      .overlay { shape.strokeBorder(.primary.opacity(0.1)).allowsHitTesting(false) }
      .clipShape(shape)
  }

  /// The name of a screen that is opened from another, or what stands in its place.
  func titled(_ title: String, @ViewBuilder _ shown: () -> some View) -> some View {
    let shown = shown()
    return navigationTitle(title)
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar { ToolbarItem(placement: .principal) { shown } }
  }
  /// The system would write it in bold.
  func titled(_ title: String) -> some View {
    titled(title) {
      Text(title).letters(.question).lineLimit(1).accessibilityAddTraits(.isHeader)
    }
  }
}

/// What a tab, or a screen opened from one, is made of: cards under each other, over the mist.
struct Cards<Content: View>: View {
  let tone: Tone
  /// Whether long words stand on no card.
  var isBare = false
  @ViewBuilder let content: Content

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) { content }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
    .mistBehind(tone, isBehindWords: isBare)
  }
}

/// The top of a screen that a tab opens.
struct ScreenTitle<Trailing: View>: View {
  let title: String
  @ViewBuilder let trailing: Trailing

  var body: some View {
    HStack(spacing: 8) {
      Text(title).letters(.title).lineLimit(1).minimumScaleFactor(0.6)
        .accessibilityAddTraits(.isHeader)
      Spacer()
      trailing
    }
    .padding(.leading, 6)
    .frame(minHeight: 44)
  }
}

/// Stands over some cards.
struct Heading: View {
  let title: String

  var body: some View {
    Text(title).letters(.label).foregroundStyle(Quiet())
      .padding(.horizontal, 8).padding(.top, 6)
      .accessibilityAddTraits(.isHeader)
  }
}

/// A round button of glass with an image alone.
struct RoundLabel: View {
  let glyph: Glyph

  var body: some View {
    Icon(glyph, size: 18).keepsInShape()
      .frame(width: 44, height: 44)
      .contentShape(.circle)
      .glassEffect(.regular.interactive(), in: .circle)
  }
}

/// A button as wide as there is room. Only one on a screen is `isMain`.
struct WideButtonStyle: ButtonStyle {
  var isMain = false
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .letters(.row)
      .foregroundStyle(
        isMain
          ? AnyShapeStyle(Ink(isOnButton: true))
          : configuration.role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary)
      )
      .padding(.horizontal, 16).padding(.vertical, 10)
      .frame(maxWidth: .infinity, minHeight: 44)
      .background(
        isMain ? AnyShapeStyle(Ink()) : AnyShapeStyle(.primary.opacity(0.1)),
        in: .rect(cornerRadius: 22)
      )
      .contentShape(.rect(cornerRadius: 22))
      .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
  }
}

extension Text {
  /// What stands in an empty field. The system's own is too faint to read.
  static func quiet(_ prompt: String) -> Text { Text(prompt).foregroundStyle(Quiet()) }
}

/// Several lines to write in. A growing TextField loses what is being converted to kanji when
/// return on a keyboard settles it, and a TextEditor keeps it.
struct Paragraphs: View {
  let prompt: String
  @Binding var text: String
  let lines: Int

  var body: some View {
    TextEditor(text: $text)
      .scrollContentBackground(.hidden)
      .scrollDisabled(true)
      .frame(minHeight: CGFloat(lines) * 22)
      .fixedSize(horizontal: false, vertical: true)
      // Where the editor puts its first letter.
      .overlay(alignment: .topLeading) {
        if text.isEmpty {
          Text(prompt).foregroundStyle(Quiet())
            .padding(.top, 8).padding(.leading, 5)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .padding(.leading, -5)
      .accessibilityLabel(prompt)
  }
}
