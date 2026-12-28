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
    Cards(desk: desk) {
      HStack(spacing: 10) {
        Icon(.search, size: 17).foregroundStyle(.secondary)
        TextField(words("Search tasks"), text: $typed)
          .focused($isTyping).autocorrectionDisabled().submitLabel(.search)
      }
      .font(.subheadline)
      .padding(.horizontal, 18).frame(minHeight: 48)
      .card(24)
      if !found.open.isEmpty { TaskList(tasks: found.open) }
      if !found.finished.isEmpty {
        Heading(title: words("Done"), count: found.finished.count)
        FinishedList(tasks: found.finished, desk: desk)
      }
      if !typed.isEmpty && found.open.isEmpty && found.finished.isEmpty {
        Notice(title: words("No task has these words"))
          .frame(maxWidth: .infinity, minHeight: 200)
      }
    }
    .scrollDismissesKeyboard(.interactively)
    .opensScreens(desk)
    .navigationTitle(words("Search"))
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button(words("Close"), systemImage: "xmark", role: .cancel) { dismiss() }
      }
    }
    .onAppear { isTyping = true }
  }
}
