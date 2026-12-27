import Stipula
import SwiftUI

struct WaitingView: View {
  let desk: Desk

  var body: some View {
    List {
      UnreadRow(desk: desk)
      if !desk.asking.isEmpty {
        Section(words("Agents that want to connect")) {
          ForEach(desk.asking, id: \.id) { AskingRow(asking: $0, desk: desk) }
        }
      }
      if !desk.questions.isEmpty {
        Section(words("Questions")) {
          ForEach(desk.questions, id: \.id) { question in
            NavigationLink(value: question) {
              VStack(alignment: .leading, spacing: 4) {
                Text(desk.title(of: question.task) ?? question.task)
                  .font(.caption).foregroundStyle(.secondary)
                Text(question.words).lineLimit(3)
              }
            }
          }
        }
      }
    }
    .overlay {
      if desk.waiting == 0 {
        NothingView(
          desk: desk, title: words("Nothing waits for you"),
          advice: words("Questions from your agents show up here."), image: "checkmark.circle")
      }
    }
    .navigationTitle(words("Waiting for you"))
    .navigationDestination(for: Question.self) { QuestionView(question: $0, desk: desk) }
    .refreshable { await desk.refresh() }
  }
}

private struct AskingRow: View {
  let asking: Asking
  let desk: Desk
  @State private var isAllowing = false

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(asking.name).font(.headline)
      Text(asking.code).font(.largeTitle.monospacedDigit().bold())
        .accessibilityLabel(asking.code.map(String.init).joined(separator: " "))
      Text(words("Allow it only if the page you opened shows this number."))
        .font(.subheadline)
      AgentOrigin(domain: asking.domain, host: asking.host)
      HStack {
        // Rows move when others ask, so a tap alone could let in another agent.
        Button(words("Allow")) { isAllowing = true }
          .buttonStyle(.borderedProminent)
          .confirmationDialog(
            words("Allow \(asking.name)?"), isPresented: $isAllowing, titleVisibility: .visible
          ) {
            Button(words("Allow")) { Task { await desk.allow(asking) } }
          } message: {
            Text(words("Its number is \(asking.code)."))
          }
        Button(words("Refuse"), role: .destructive) { Task { await desk.refuse(asking) } }
          .buttonStyle(.bordered)
      }
      .disabled(desk.busy.contains(.asking(asking.id)))
    }
    .padding(.vertical, 4)
  }
}

/// Who an agent is, as far as anyone has checked.
struct AgentOrigin: View {
  let domain: String?
  let host: String

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if let domain {
        Label(words("Published by \(domain)"), systemImage: "checkmark.seal")
      } else {
        Label(
          words("It gave this name itself. Nobody has checked it."),
          systemImage: "questionmark.circle")
      }
      Label(words("Access goes to \(host)"), systemImage: "arrow.right.circle")
    }
    .font(.caption)
    .foregroundStyle(.secondary)
    .fixedSize(horizontal: false, vertical: true)
  }
}
