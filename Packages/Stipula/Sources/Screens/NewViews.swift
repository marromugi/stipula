import Stipula
import SwiftUI

struct NewTaskView: View {
  let desk: Desk
  @State private var project: String?
  @State private var title = ""
  @State private var text = ""

  /// The only project there is needs no choosing.
  private var chosen: String? {
    project ?? (desk.projects.count == 1 ? desk.projects.first?.id : nil)
  }

  var body: some View {
    Form {
      Group {
        Picker(
          words("Project"),
          selection: .init {
            chosen
          } set: {
            project = $0
          }
        ) {
          if chosen == nil { Text(words("Choose")).tag(String?.none) }
          ForEach(desk.projects, id: \.id) { Text($0.name).tag(Optional($0.id)) }
        }
        TextField(words("Title"), text: $title)
        Paragraphs(
          prompt: words("What you want, and what done looks like"), text: $text, lines: 5)
      }
      .listRowBackground(Color.primary.opacity(0.07))
    }
    .navigationTitle(words("New task"))
    .addingButtons(isReady: chosen != nil && !title.isBlank && !text.isBlank, desk: desk) {
      guard let chosen else { return false }
      return await desk.addTask(to: chosen, title: title, words: text)
    }
  }
}

struct NewProjectView: View {
  let desk: Desk
  @State private var id = ""
  @State private var name = ""

  var body: some View {
    Form {
      Group {
        TextField(words("Name"), text: $name)
        Section {
          TextField(words("ID"), text: $id)
            .autocorrectionDisabled()
            #if os(iOS)
              .textInputAutocapitalization(.never)
            #endif
        } footer: {
          Text(
            words(
              "Small letters and digits, starting with a letter. It stands before the number of each task, as in app-1."
            ))
        }
      }
      .listRowBackground(Color.primary.opacity(0.07))
    }
    .navigationTitle(words("New project"))
    .addingButtons(
      isReady: id.wholeMatch(of: /[a-z][a-z0-9]{0,19}/) != nil && !name.isBlank, desk: desk
    ) {
      await desk.add(Project(id: id, name: name))
    }
  }
}

extension String {
  fileprivate var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

extension View {
  /// The two ways out of a sheet that adds something. What was typed stays when it could not be added.
  fileprivate func addingButtons(
    isReady: Bool, desk: Desk, add: @escaping () async -> Bool
  ) -> some View {
    modifier(AddingButtons(isReady: isReady, desk: desk, add: add))
  }
}

private struct AddingButtons: ViewModifier {
  let isReady: Bool
  let desk: Desk
  let add: () async -> Bool
  @Environment(\.dismiss) private var dismiss

  func body(content: Content) -> some View {
    content
      .font(.subheadline)
      .mistBehind(isLit: false)
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .safeAreaInset(edge: .bottom) {
        if let trouble = desk.unadded {
          VStack {
            Text(trouble.title).bold()
            Text(trouble.advice)
          }
          .font(.footnote).multilineTextAlignment(.center).padding()
        }
      }
      .onAppear { desk.dismissTrouble() }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(words("Cancel"), role: .cancel) { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(words("Add")) {
            Task {
              if await add() { dismiss() }
            }
          }
          .disabled(!isReady || desk.busy.contains(.adding))
        }
      }
  }
}
