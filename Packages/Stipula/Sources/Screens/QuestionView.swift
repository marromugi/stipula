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
    Form {
      if !isOpen {
        Label(words("This question is no longer open."), systemImage: "checkmark.circle")
      }
      Section {
        Text(question.words).textSelection(.enabled)
        if question.kind == .approval {
          Label(
            words("This spends money or can’t be undone."), systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(.orange)
        }
        NavigationLink(desk.title(of: question.task) ?? question.task) {
          TaskView(task: OpenedTask(question.task, desk: desk), desk: desk)
        }
        .font(.subheadline)
      }
      if !question.options.isEmpty {
        Section(words("Options")) {
          ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
            Button {
              choice = choice == index ? nil : index
            } label: {
              HStack {
                VStack(alignment: .leading) {
                  Text(option)
                  if index == question.recommended {
                    Text(words("Recommended")).font(.caption).foregroundStyle(.secondary)
                  }
                }
                Spacer()
                if choice == index { Image(systemName: "checkmark").foregroundStyle(.tint) }
              }
            }
            .foregroundStyle(.primary)
            .accessibilityAddTraits(choice == index ? .isSelected : [])
          }
        }
      }
      Section(words("In your own words")) {
        TextField(words("Answer"), text: $typed, axis: .vertical).lineLimit(3...10)
      }
    }
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button(words("Send")) {
          guard let answer else { return }
          Task { if await desk.answer(question, answer) { dismiss() } }
        }
        .disabled(answer == nil || !isOpen || desk.busy.contains(.question(question.id)))
      }
    }
    .navigationTitle(words("Question"))
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
