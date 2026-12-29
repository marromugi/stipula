import Stipula
import SwiftUI

struct NewTaskView: View {
  let desk: Desk
  /// Where it goes unless the person chooses another.
  let preset: String
  @State private var project: String?
  @State private var title = ""
  @State private var text = ""

  private var chosen: String { project ?? preset }

  init(desk: Desk, project: String) {
    self.desk = desk
    preset = project
  }

  var body: some View {
    Form {
      Group {
        Menu {
          Picker(
            words("Project"),
            selection: .init {
              chosen
            } set: {
              project = $0
            }
          ) {
            ForEach(desk.projects, id: \.id) { Text($0.name).tag($0.id) }
          }
          .pickerStyle(.inline)
        } label: {
          // The system's own picker keeps its size of letters.
          HStack(spacing: 6) {
            Text(words("Project"))
            Spacer()
            Text(desk.projects.first { $0.id == chosen }?.name ?? chosen)
            Image(systemName: "chevron.up.chevron.down").accessibilityHidden(true)
          }
          .letters(.row)
          .frame(maxWidth: .infinity, minHeight: 44)
          .contentShape(.rect)
        }
        .listRowInsets(.vertical, 0)
        TextField(words("Title"), text: $title, prompt: .quiet(words("Title")))
        Paragraphs(
          prompt: words("What you want, and what done looks like"), text: $text, lines: 5)
      }
      .listRowBackground(Color.primary.opacity(0.07))
    }
    .titled(words("New task"))
    .sending(words("Add"), isReady: !title.isBlank && !text.isBlank, desk: desk) {
      await desk.addTask(to: chosen, title: title, words: text)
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
        TextField(words("Name"), text: $name, prompt: .quiet(words("Name")))
        Section {
          TextField(words("ID"), text: $id, prompt: .quiet(words("ID")))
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
    .titled(words("New project"))
    .sending(
      words("Add"), isReady: id.wholeMatch(of: /[a-z][a-z0-9]{0,19}/) != nil && !name.isBlank,
      desk: desk
    ) {
      await desk.add(ProjectInput(id: id, name: name))
    }
  }
}

extension String {
  var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

extension View {
  /// The two ways out of a sheet that sends something. What was typed stays when it wasn't taken.
  func sending(
    _ title: String, isReady: Bool, desk: Desk, send: @escaping () async -> Bool
  ) -> some View {
    modifier(Sending(title: title, isReady: isReady, desk: desk, send: send))
  }
}

private struct Sending: ViewModifier {
  let title: String
  let isReady: Bool
  let desk: Desk
  let send: () async -> Bool
  @Environment(\.dismiss) private var dismiss

  func body(content: Content) -> some View {
    content
      .letters(.row)
      .mistBehind(.none)
      .safeAreaInset(edge: .bottom) {
        // The alert of the screen under a sheet does not show.
        if let trouble = desk.unadded ?? desk.trouble {
          VStack(spacing: 2) {
            Text(trouble.title)
            Text(trouble.advice).foregroundStyle(Quiet())
          }
          .letters(.label).multilineTextAlignment(.center).padding()
          .frame(maxWidth: .infinity)
          .card()
          .padding(.horizontal, 16).padding(.bottom, 8)
        }
      }
      .onAppear { desk.dismissTrouble() }
      // Only here is it told that this failed.
      .interactiveDismissDisabled(desk.busy.contains(.adding))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(words("Cancel"), systemImage: "xmark", role: .cancel) { dismiss() }
            .disabled(desk.busy.contains(.adding))
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(title, systemImage: "checkmark") {
            Task {
              if await send() { dismiss() }
            }
          }
          .disabled(!isReady || desk.busy.contains(.adding))
        }
      }
  }
}
