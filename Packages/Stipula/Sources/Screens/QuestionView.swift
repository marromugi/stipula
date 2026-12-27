import Stipula
import SwiftUI

struct QuestionView: View {
  let question: Question
  let desk: Desk
  @State private var choice: Int?
  @State private var typed = ""
  @Environment(\.dismiss) private var dismiss

  /// What was picked, and what was written with it.
  private var answer: String? {
    let written = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    let parts = [choice.map { question.options[$0] }, written.isEmpty ? nil : written]
      .compactMap(\.self)
    return parts.isEmpty ? nil : parts.joined(separator: "\n")
  }
  /// Its agent may have settled it elsewhere while it was read here.
  private var isOpen: Bool { desk.questions.contains { $0.id == question.id } }

  var body: some View {
    List {
      if !isOpen {
        Label(words("This question is no longer open."), systemImage: "checkmark.circle")
          .font(.footnote.bold())
          .bareRow()
      }
      VStack(alignment: .leading, spacing: 10) {
        QuestionKind(question: question)
        Text(question.words).font(.mincho(22, relativeTo: .title2)).lineSpacing(5)
          .textSelection(.enabled)
      }
      .bareRow()
      NavigationLink {
        TaskView(task: OpenedTask(question.task, desk: desk), desk: desk)
      } label: {
        Text(desk.title(of: question.task) ?? question.task)
          .font(.footnote).foregroundStyle(.secondary)
      }
      .bareRow()
      ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
        OptionRow(
          option: option, isRecommended: index == question.recommended, isChosen: choice == index
        ) {
          choice = choice == index ? nil : index
        }
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(words("In your own words")).font(.caption.bold()).foregroundStyle(.secondary)
          .accessibilityHidden(true)
        Paragraphs(prompt: words("Answer"), text: $typed, lines: 3).font(.subheadline)
      }
      .plainRow()
    }
    .scrollDismissesKeyboard(.interactively)
    .onBackdrop(isLit: desk.waiting > 0)
    .safeAreaInset(edge: .bottom) {
      Button {
        guard let answer else { return }
        Task { if await desk.answer(question, answer) { dismiss() } }
      } label: {
        if let choice {
          Text(words("Send “\(question.options[choice])”")).lineLimit(2)
        } else {
          Text(words("Send"))
        }
      }
      .buttonStyle(SignalButtonStyle())
      .disabled(answer == nil || !isOpen || desk.busy.contains(.question(question.id)))
      .padding(.horizontal, 16).padding(.bottom, 8)
    }
    .navigationTitle(question.task)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}

private struct OptionRow: View {
  let option: String
  let isRecommended: Bool
  let isChosen: Bool
  let choose: () -> Void
  @Environment(\.colorScheme) private var colorScheme

  private var paper: Color { colorScheme == .dark ? .black : .white }

  var body: some View {
    Button(action: choose) {
      HStack(spacing: 14) {
        VStack(alignment: .leading, spacing: 1) {
          Text(option).font(.subheadline.bold())
          if isRecommended { Text(words("Recommended")).font(.caption) }
        }
        Spacer()
        if isChosen { Image(systemName: "checkmark").font(.subheadline.bold()) }
      }
      .padding(.horizontal, 18).padding(.vertical, 10)
      .frame(minHeight: 50)
      .foregroundStyle(isChosen ? paper : .primary)
      .background(isChosen ? Color.primary : .clear, in: .rect(cornerRadius: 16))
      .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.18)) }
      .contentShape(.rect(cornerRadius: 16))
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
    .bareRow()
    .listRowInsets(.init(top: 4, leading: 20, bottom: 4, trailing: 20))
  }
}
