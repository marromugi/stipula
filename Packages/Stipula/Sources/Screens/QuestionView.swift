import Stipula
import SwiftUI

struct QuestionView: View {
  let question: Question
  let desk: Desk
  @State private var choice: String?
  @State private var typed = ""
  @Environment(\.dismiss) private var dismiss

  /// What was written says more than what was picked.
  private var answer: String? {
    let written = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    return written.isEmpty ? choice : written
  }

  var body: some View {
    Form {
      Section {
        Text(question.words).textSelection(.enabled)
        if question.kind == .approval {
          Label(
            words("This spends money or can’t be undone."), systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(.orange)
        }
        NavigationLink(desk.title(of: question.task) ?? question.task) {
          TaskView(task: question.task, desk: desk)
        }
        .font(.subheadline)
      }
      if !question.options.isEmpty {
        Section(words("Options")) {
          ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
            Button {
              choice = choice == option ? nil : option
            } label: {
              HStack {
                VStack(alignment: .leading) {
                  Text(option)
                  if index == question.recommended {
                    Text(words("Recommended")).font(.caption).foregroundStyle(.secondary)
                  }
                }
                Spacer()
                if choice == option { Image(systemName: "checkmark").foregroundStyle(.tint) }
              }
            }
            .foregroundStyle(.primary)
            .accessibilityAddTraits(choice == option ? .isSelected : [])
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
        .disabled(answer == nil || desk.busy.contains(.question(question.id)))
      }
    }
    .navigationTitle(words("Question"))
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
