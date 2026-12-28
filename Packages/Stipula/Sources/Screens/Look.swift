import Stipula
import SwiftUI

extension Color {
  /// Only for what needs the person, and for what they send.
  static let signal = Color(red: 1, green: 0.42, blue: 0.17)
}

extension Color {
  /// Every one is read at 4.5 to 1 or more on code over the mist, but for
  /// a few spots while the mist is lit. None is near `signal`.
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

/// A color that means one thing everywhere, and nothing else is colored.
struct Meaning: ShapeStyle {
  private let light: Color
  private let dark: Color

  static let waiting = Meaning(
    light: Color(red: 0.96, green: 0.35, blue: 0.04), dark: Color(red: 1, green: 0.54, blue: 0.24))
  static let working = Meaning(
    light: Color(red: 0.04, green: 0.45, blue: 1), dark: Color(red: 0.3, green: 0.65, blue: 1))
  static let finished = Meaning(
    light: Color(red: 0.05, green: 0.62, blue: 0.27), dark: Color(red: 0.2, green: 0.88, blue: 0.42)
  )
  static let decided = Meaning(
    light: Color(red: 0.58, green: 0.2, blue: 0.94), dark: Color(red: 0.78, green: 0.57, blue: 1))

  func resolve(in environment: EnvironmentValues) -> Color {
    environment.colorScheme == .dark ? dark : light
  }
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
    Color(white: environment.colorScheme == .dark ? 0.8 : 0.3)
  }
}

/// How a task stands, as a dot beside the word for it.
struct Dot: View {
  let meaning: Meaning?

  var body: some View {
    Group {
      if let meaning {
        Circle().fill(meaning)
      } else {
        Circle().strokeBorder(.secondary, lineWidth: 1.5)
      }
    }
    .frame(width: 9, height: 9)
    .accessibilityHidden(true)
  }
}

/// Slow mist behind a screen. It is lit while something waits for the person.
private struct Backdrop: View {
  let isLit: Bool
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
          heat: isLit ? (isDark ? 0.6 : 0.45) : 0, isDark: isDark)
      }
      .animation(.easeInOut(duration: 1.5), value: isLit)
    }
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
  var heat: Double
  let isDark: Bool

  var animatableData: Double {
    get { heat }
    set { heat = newValue }
  }

  var body: some View {
    Rectangle()
      .fill(isDark ? .black : .white)
      .colorEffect(
        ShaderLibrary.bundle(.module).mist(
          .float2(size), .float(seconds), .float(isDark ? 0.26 : 0.16), .float(heat),
          .color(isDark ? .white : .black), .color(.signal)))
  }
}

extension View {
  func mistBehind(isLit: Bool) -> some View {
    scrollContentBackground(.hidden)
      .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
      .background { Backdrop(isLit: isLit) }
  }
}

extension View {
  /// Glass that a thing to read or to press stands on.
  func card(_ radius: CGFloat = 30, isPressed: Bool = false) -> some View {
    glassEffect(isPressed ? .regular.interactive() : .regular, in: .rect(cornerRadius: radius))
  }
}

/// What a tab, or a screen opened from one, is made of: cards under each other, over the mist.
struct Cards<Content: View>: View {
  let desk: Desk
  @ViewBuilder let content: Content

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) { content }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
    .mistBehind(isLit: desk.waiting > 0)
  }
}

/// The top of a screen that a tab opens.
struct ScreenTitle<Trailing: View>: View {
  let title: String
  @ViewBuilder let trailing: Trailing

  var body: some View {
    HStack(spacing: 8) {
      Text(title).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
        .accessibilityAddTraits(.isHeader)
      Spacer()
      trailing
    }
    .padding(.leading, 6)
    .frame(minHeight: 44)
  }
}

/// Stands over some cards, with how many things there are.
struct Heading: View {
  let title: String
  var count: Int?

  var body: some View {
    HStack {
      Text(title)
      Spacer()
      if let count { Text(verbatim: "\(count)").foregroundStyle(Quiet()) }
    }
    .font(.footnote.weight(.semibold))
    .padding(.horizontal, 8).padding(.top, 6)
    .accessibilityElement(children: .combine)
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
      .font(.subheadline.weight(.semibold))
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
          Text(prompt).foregroundStyle(.tertiary)
            .padding(.top, 8).padding(.leading, 5)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .padding(.leading, -5)
      .accessibilityLabel(prompt)
  }
}
