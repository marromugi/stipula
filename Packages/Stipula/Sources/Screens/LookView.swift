import Stipula
import SwiftUI

/// Where a project gets the image and the color it is told by.
struct LookView: View {
  let project: Project
  let desk: Desk
  @State private var icon: String?
  @State private var color: ProjectColor
  @State private var typed = ""
  @State private var group: Mark.Group?

  init(project: Project, desk: Desk) {
    self.project = project
    self.desk = desk
    _icon = State(initialValue: project.look?.icon)
    _color = State(initialValue: project.look?.color ?? .blue)
  }

  private var look: ProjectLook? { icon.map { ProjectLook(icon: $0, color: color) } }
  private var shown: [Mark] {
    Mark.all.filter {
      (group == nil || $0.group == group)
        && (typed.isBlank || $0.title.localizedStandardContains(typed))
    }
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        ProjectMark(name: project.name, look: look, size: 96).accessibilityHidden(true)
        Text(project.name).letters(.question)
        colors
        HStack(spacing: 10) {
          Icon(.search, size: 17).foregroundStyle(Quiet())
          TextField(words("Search"), text: $typed, prompt: .quiet(words("Search")))
            .autocorrectionDisabled().submitLabel(.search)
        }
        .letters(.row)
        .padding(.horizontal, 16).frame(minHeight: 46)
        .background(.primary.opacity(0.08), in: .capsule)
        groups
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 8)], spacing: 8) {
          ForEach(shown) { button(for: $0) }
        }
      }
      .padding(.horizontal, 16).padding(.vertical, 8)
    }
    .scrollDismissesKeyboard(.immediately)
    .titled(words("Icon"))
    .sending(words("Save"), isReady: look != nil && look != project.look, desk: desk) {
      guard let look else { return false }
      return await desk.set(look, of: project.id)
    }
  }

  private var colors: some View {
    HStack(spacing: 0) {
      ForEach(ProjectColor.allCases, id: \.self) { color in
        Button {
          self.color = color
        } label: {
          Circle().fill(color.paint).frame(width: 28, height: 28)
            .padding(4)
            .overlay {
              if color == self.color { Circle().strokeBorder(.primary, lineWidth: 2) }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(color == self.color ? .isSelected : [])
      }
    }
  }

  private var groups: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 2) {
        ForEach([nil] + Mark.Group.allCases.map(Optional.init), id: \.self) { group in
          Button {
            self.group = group
          } label: {
            Text(group?.title ?? words("All")).letters(.label)
              .padding(.horizontal, 9).frame(minHeight: 44)
              .background(.primary.opacity(group == self.group ? 0.14 : 0), in: .capsule)
              .contentShape(.capsule)
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(group == self.group ? .isSelected : [])
        }
      }
    }
    .scrollIndicators(.hidden)
  }

  private func button(for mark: Mark) -> some View {
    let isChosen = mark.id == icon
    return Button {
      icon = mark.id
    } label: {
      Icon(mark, size: 32).keepsInShape()
        .foregroundStyle(isChosen ? AnyShapeStyle(Ink(isOnButton: true)) : AnyShapeStyle(.primary))
        .frame(maxWidth: .infinity, minHeight: 62)
        .background(
          isChosen ? AnyShapeStyle(color.paint) : AnyShapeStyle(.clear),
          in: .rect(cornerRadius: 20)
        )
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(mark.title)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}
