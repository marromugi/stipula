import Stipula
import SwiftUI

/// Finds a task by its words, open or finished.
struct SearchView: View {
  let desk: Desk
  @State private var typed = ""
  @FocusState private var isTyping: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let found = desk.find(typed)
    Cards(tone: .none) {
      HStack(spacing: 10) {
        Icon(.search, size: 17).foregroundStyle(Quiet())
        TextField(words("Search tasks"), text: $typed, prompt: .quiet(words("Search tasks")))
          .focused($isTyping).autocorrectionDisabled().submitLabel(.search)
      }
      .letters(.row)
      .padding(.horizontal, 18).frame(minHeight: 48)
      .card()
      if !found.open.isEmpty {
        Rows(items: found.open, id: \.task.id) { open in
          NavigationLink(value: Screen.task(open.task.id)) {
            Row(title: open.task.title, caption: Standing(of: open).title, end: .chevron) {
              ProjectMark(desk.project(of: open.task.id))
            }
          }
          .buttonStyle(.plain)
        }
      }
      if !found.finished.isEmpty {
        Heading(title: words("Done"))
        FinishedList(tasks: found.finished, desk: desk, saysDay: true)
      }
      if !found.open.isEmpty || !found.finished.isEmpty {
        UnreadLabel(desk: desk, needsPast: true)
      } else if !typed.isBlank {
        NothingView(desk: desk, title: words("No task has these words"), needsPast: true)
          .frame(maxWidth: .infinity, minHeight: 200)
      }
    }
    .scrollDismissesKeyboard(.interactively)
    .opensScreens(desk)
    .titled(words("Search"))
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button(words("Close"), systemImage: "xmark", role: .cancel) { dismiss() }
      }
    }
    .onAppear { isTyping = true }
  }
}
