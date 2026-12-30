import Stipula
import SwiftUI

/// A question with the ways to answer it, right where it is read.
struct AnswerView: View {
  let question: Question
  let desk: Desk
  /// Whether there is room for words of their own.
  var takesWords = true
  @State private var typed = ""
  /// What was pressed, until the person says that it may go.
  @State private var chosen: String?
  @State private var isSendingWords = false

  private var written: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      options
      if takesWords { ownWords }
    }
    .disabled(desk.busy.contains(.question(question.id)))
  }

  /// Two that are short stand side by side.
  @ViewBuilder private var options: some View {
    let all = Array(question.options.enumerated())
    if all.count == 2 {
      ViewThatFits(in: .horizontal) {
        EvenRow(spacing: 8) {
          ForEach(all, id: \.offset) { index, option in
            button(option, index) {
              HStack(spacing: 7) {
                Text(option).lineLimit(1)
                star(index)
              }
            }
          }
        }
        stacked(all)
      }
    } else {
      stacked(all)
    }
  }

  private func stacked(_ all: [(offset: Int, element: String)]) -> some View {
    VStack(spacing: 8) {
      ForEach(all, id: \.offset) { index, option in
        button(option, index) {
          HStack(spacing: 7) {
            Text(option).multilineTextAlignment(.leading)
              .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            star(index)
          }
        }
      }
    }
  }

  private func button(
    _ option: String, _ index: Int, @ViewBuilder label: () -> some View
  ) -> some View {
    let isRecommended = index == question.recommended
    return Button {
      chosen = option
    } label: {
      label()
    }
    .buttonStyle(WideButtonStyle(isMain: isRecommended))
    .accessibilityLabel(isRecommended ? "\(option), \(words("Recommended"))" : option)
    .alert(
      asks,
      isPresented: .init {
        chosen == option
      } set: {
        if !$0 { chosen = nil }
      }
    ) {
      Button(words("Cancel"), role: .cancel) {}
      Button(isLong(option) ? words("Send") : words("Send “\(option)”")) { send(option) }
    } message: {
      alsoSent(isLong(option) ? option : nil, takesWords ? written : nil)
    }
  }

  /// With large letters the end of a long window is cut, so what can't be undone is said first.
  private var asks: String {
    let ask = words("Send this answer?")
    return question.kind == .approval
      ? "\(words("This spends money or can’t be undone."))\n\(ask)" : ask
  }

  /// All that is sent beside what the button says, in one text, as the window shows only one.
  @ViewBuilder private func alsoSent(_ sent: String?...) -> some View {
    let lines = sent.compactMap(\.self).filter { !$0.isEmpty }
    if !lines.isEmpty { Text(verbatim: lines.joined(separator: "\n\n")) }
  }

  /// The button of the window keeps to one line, so a long answer stands over it in full.
  private func isLong(_ option: String) -> Bool { option.count > 8 }

  @ViewBuilder private func star(_ index: Int) -> some View {
    if index == question.recommended {
      Icon(.recommended, size: 15).foregroundStyle(Color(red: 0.93, green: 0.62, blue: 0.05))
    }
  }

  private var ownWords: some View {
    HStack(alignment: .bottom, spacing: 6) {
      Paragraphs(
        prompt: question.options.isEmpty ? words("Answer") : words("Add a word"),
        text: $typed, lines: 1
      )
      .letters(.row)
      if !written.isEmpty {
        Button {
          isSendingWords = true
        } label: {
          Image(systemName: "arrow.up").letters(.label).keepsInShape()
            .foregroundStyle(Ink(isOnButton: true))
            .frame(width: 32, height: 32).background(Ink(), in: .circle)
            .frame(minWidth: 44, minHeight: 36)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words("Send"))
        .alert(asks, isPresented: $isSendingWords) {
          Button(words("Cancel"), role: .cancel) {}
          Button(words("Send")) { send(nil) }
        } message: {
          alsoSent(written)
        }
      }
    }
    .padding(.leading, 18).padding(.trailing, written.isEmpty ? 18 : 2).padding(.vertical, 4)
    .frame(minHeight: 44)
    .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.18)) }
  }

  /// What was picked, and under it what was written with it.
  private func send(_ option: String?) {
    let answer = [option, written.isEmpty ? nil : written].compactMap(\.self)
      .joined(separator: "\n")
    Task { if await desk.answer(question, answer) { typed = "" } }
  }
}

/// Side by side, each as wide as the others. Its own width is what the widest needs times their
/// number: a stack would only ask for the sum, and cut the longer one.
private struct EvenRow: Layout {
  let spacing: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard !subviews.isEmpty else { return .zero }
    let count = CGFloat(subviews.count)
    let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
    let width = proposal.width ?? widest * count + spacing * (count - 1)
    let each = ProposedViewSize(width: share(of: width, count), height: nil)
    return CGSize(
      width: width, height: subviews.map { $0.sizeThatFits(each).height }.max() ?? 0)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let width = share(of: bounds.width, CGFloat(subviews.count))
    for (index, view) in subviews.enumerated() {
      view.place(
        at: CGPoint(x: bounds.minX + CGFloat(index) * (width + spacing), y: bounds.minY),
        proposal: ProposedViewSize(width: width, height: bounds.height))
    }
  }

  private func share(of width: CGFloat, _ count: CGFloat) -> CGFloat {
    max(0, (width - spacing * (count - 1)) / count)
  }
}

extension Question {
  /// Its words in a list, without the marks of Markdown.
  var firstLine: String { Block.firstLine(of: words) ?? words }
}

/// What a question is about, over its words.
struct QuestionWords: View {
  let question: Question

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      MarkdownText(text: question.words).letters(.question).lineSpacing(4)
      if question.kind == .approval {
        Text(words("This spends money or can’t be undone."))
          .letters(.label).foregroundStyle(Quiet())
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
  }
}
