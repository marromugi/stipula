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

extension Font {
  /// Headings are set in Mincho.
  static func mincho(_ size: CGFloat, relativeTo style: TextStyle) -> Font {
    .custom("HiraMinProN-W6", size: size, relativeTo: style)
  }
  /// Numbers, IDs and other short things that are looked up.
  static func condensed(_ style: TextStyle) -> Font {
    .system(style).weight(.semibold).width(.condensed)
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
          heat: isLit ? (isDark ? 0.46 : 0.34) : 0, isDark: isDark)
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
          .float2(size), .float(seconds), .float(isDark ? 0.21 : 0.14), .float(heat),
          .color(isDark ? .white : .black), .color(.signal)))
  }
}

extension View {
  /// What every screen stands on: its lists have no ground of their own.
  func onBackdrop(isLit: Bool) -> some View {
    listStyle(.plain).mistBehind(isLit: isLit)
  }

  func mistBehind(isLit: Bool) -> some View {
    scrollContentBackground(.hidden)
      .scrollEdgeEffectStyle(.soft, for: .top)
      .background { Backdrop(isLit: isLit) }
  }

  /// A row without a ground, as wide as the headings.
  func plainRow(top: CGFloat = 12, bottom: CGFloat = 12) -> some View {
    listRowBackground(Color.clear)
      .listRowInsets(.init(top: top, leading: 20, bottom: bottom, trailing: 20))
  }

  /// A row that no line is drawn under.
  func bareRow(top: CGFloat = 12, bottom: CGFloat = 12) -> some View {
    plainRow(top: top, bottom: bottom).listRowSeparator(.hidden)
  }
}

/// The top of a screen that a tab opens. It stays while the list under it moves.
struct ScreenTitle<Trailing: View>: View {
  let title: String
  /// Only for the look, so it isn't translated or read out.
  let caption: String
  @ViewBuilder let trailing: Trailing

  var body: some View {
    HStack(alignment: .bottom) {
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: caption)
          .font(.condensed(.caption)).kerning(1).foregroundStyle(.secondary)
          .accessibilityHidden(true)
        Text(title).font(.mincho(34, relativeTo: .largeTitle)).accessibilityAddTraits(.isHeader)
      }
      Spacer()
      trailing
    }
    .padding(.horizontal, 20)
    .padding(.top, 12)
    .padding(.bottom, 8)
  }
}

/// Stands over a part of a list, with how many there are.
struct Heading: View {
  let title: String
  var count: Int?

  var body: some View {
    VStack(spacing: 5) {
      HStack(alignment: .firstTextBaseline) {
        Text(title).font(.mincho(16, relativeTo: .headline))
        Spacer()
        if let count { Text(verbatim: "\(count)").font(.condensed(.headline)) }
      }
      Rectangle().frame(height: 1.5)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
    .bareRow(top: 18, bottom: 0)
  }
}

/// Marks what needs the person.
struct Tag: View {
  let text: String

  var body: some View {
    Text(text)
      .font(.caption.weight(.heavy)).foregroundStyle(.black)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 8).padding(.vertical, 2)
      .background(.signal, in: .rect(cornerRadius: 5))
  }
}

/// For what goes to an agent, or leads to what one waits for.
struct SignalButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.callout.weight(.heavy)).foregroundStyle(.black)
      .multilineTextAlignment(.center)
      .padding(.horizontal, 18).padding(.vertical, 12)
      .frame(maxWidth: .infinity, minHeight: 48)
      .background(.signal, in: .rect(cornerRadius: 24))
      .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
      .background(.background, in: .rect(cornerRadius: 24))
  }
}

extension ShapeStyle where Self == Color {
  static var signal: Color { .signal }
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
