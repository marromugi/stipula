import Stipula
import SwiftUI

typealias ProjectColor = ProjectLook.ColorPayload

/// An image a project can be told by. Its id is kept on the server, so it never changes.
struct Mark: Identifiable {
  enum Group: CaseIterable {
    case living, nature, food, places, play, work

    var title: String {
      switch self {
      case .living: words("Living")
      case .nature: words("Nature")
      case .food: words("Food")
      case .places: words("Places")
      case .play: words("Play")
      case .work: words("Work")
      }
    }
  }

  let id: String
  let title: String
  let group: Group
  let systemName: String

  private init(_ id: String, _ title: String, _ group: Group, _ systemName: String) {
    self.id = id
    self.title = title
    self.group = group
    self.systemName = systemName
  }

  static func named(_ id: String) -> Mark? { byId[id] }
  private static let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

  static let all: [Mark] = [
    .init("home", words("House"), .living, "house.fill"),
    .init("family", words("Family"), .living, "figure.2.and.child.holdinghands"),
    .init("baby", words("Baby"), .living, "figure.child"),
    .init("cat", words("Cat"), .nature, "cat.fill"),
    .init("dog", words("Dog"), .nature, "dog.fill"),
    .init("sofa", words("Sofa"), .living, "sofa.fill"),
    .init("bed", words("Bed"), .living, "bed.double.fill"),
    .init("bath", words("Bath"), .living, "bathtub.fill"),
    .init("washer", words("Washing machine"), .living, "washer.fill"),
    .init("fridge", words("Fridge"), .living, "refrigerator.fill"),
    .init("lamp", words("Lamp"), .living, "lamp.desk.fill"),
    .init("clothes", words("Clothes"), .living, "tshirt.fill"),
    .init("shoes", words("Shoes"), .living, "shoe.fill"),
    .init("glasses", words("Glasses"), .living, "eyeglasses"),
    .init("umbrella", words("Umbrella"), .living, "umbrella.fill"),
    .init("gift", words("Gift"), .living, "gift.fill"),
    .init("flower", words("Flower"), .nature, "camera.macro"),
    .init("sprout", words("Sprout"), .nature, "leaf.arrow.circlepath"),
    .init("leaf", words("Leaf"), .nature, "leaf.fill"),
    .init("tree", words("Tree"), .nature, "tree.fill"),
    .init("clover", words("Clover"), .nature, "suit.club.fill"),
    .init("sun", words("Sun"), .nature, "sun.max.fill"),
    .init("moon", words("Moon"), .nature, "moon.fill"),
    .init("rain", words("Rain"), .nature, "cloud.rain.fill"),
    .init("snow", words("Snow"), .nature, "snowflake"),
    .init("flame", words("Flame"), .nature, "flame.fill"),
    .init("drop", words("Drop of water"), .nature, "drop.fill"),
    .init("mountain", words("Mountain"), .nature, "mountain.2.fill"),
    .init("bear", words("Bear"), .nature, "teddybear.fill"),
    .init("bird", words("Bird"), .nature, "bird.fill"),
    .init("fish", words("Fish"), .nature, "fish.fill"),
    .init("whale", words("Whale"), .nature, "water.waves"),
    .init("rabbit", words("Rabbit"), .nature, "hare.fill"),
    .init("turtle", words("Turtle"), .nature, "tortoise.fill"),
    .init("ladybug", words("Ladybug"), .nature, "ladybug.fill"),
    .init("pan", words("Frying pan"), .food, "frying.pan.fill"),
    .init("coffee", words("Coffee bean"), .food, "cup.and.saucer.fill"),
    .init("apple", words("Apple"), .food, "leaf.circle.fill"),
    .init("carrot", words("Carrot"), .food, "carrot.fill"),
    .init("sushi", words("Sushi"), .food, "fish.circle.fill"),
    .init("egg", words("Egg"), .food, "oval.portrait.fill"),
    .init("drink", words("Drink"), .food, "waterbottle.fill"),
    .init("cheers", words("Cheers"), .food, "wineglass.fill"),
    .init("chopsticks", words("Chopsticks"), .food, "fork.knife"),
    .init("cake", words("Cake"), .food, "birthday.cake.fill"),
    .init("bread", words("Bread"), .food, "square.stack.3d.up.fill"),
    .init("pizza", words("Pizza"), .food, "triangle.fill"),
    .init("building", words("Building"), .places, "building.2.fill"),
    .init("shop", words("Shop"), .places, "storefront.fill"),
    .init("school", words("School"), .places, "graduationcap.fill"),
    .init("hospital", words("Hospital"), .places, "cross.fill"),
    .init("factory", words("Factory"), .places, "building.fill"),
    .init("airplane", words("Airplane"), .places, "airplane"),
    .init("bicycle", words("Bicycle"), .places, "bicycle"),
    .init("globe", words("Globe"), .places, "globe.asia.australia.fill"),
    .init("tent", words("Tent"), .places, "tent.fill"),
    .init("car", words("Car"), .places, "car.fill"),
    .init("train", words("Train"), .places, "tram.fill"),
    .init("ship", words("Ship"), .places, "ferry.fill"),
    .init("map", words("Map"), .places, "map.fill"),
    .init("bookshelf", words("Bookshelf"), .play, "books.vertical.fill"),
    .init("dictionary", words("Dictionary"), .work, "character.book.closed.fill"),
    .init("camera", words("Camera"), .play, "camera.fill"),
    .init("game", words("Game"), .play, "gamecontroller.fill"),
    .init("guitar", words("Guitar"), .play, "guitars.fill"),
    .init("piano", words("Piano"), .play, "pianokeys"),
    .init("dumbbell", words("Dumbbell"), .play, "dumbbell.fill"),
    .init("baseball", words("Baseball"), .play, "baseball.fill"),
    .init("basketball", words("Basketball"), .play, "basketball.fill"),
    .init("tennis", words("Tennis"), .play, "tennis.racket"),
    .init("dice", words("Dice"), .play, "dice.fill"),
    .init("film", words("Film"), .play, "movieclapper.fill"),
    .init("music", words("Music"), .play, "music.note"),
    .init("balloon", words("Balloon"), .play, "balloon.fill"),
    .init("fireworks", words("Fireworks"), .play, "fireworks"),
    .init("palette", words("Palette"), .play, "paintpalette.fill"),
    .init("laptop", words("Laptop"), .work, "laptopcomputer"),
    .init("phone", words("Phone"), .work, "iphone"),
    .init("code", words("Code"), .work, "chevron.left.forwardslash.chevron.right"),
    .init("terminal", words("Terminal"), .work, "apple.terminal.fill"),
    .init("database", words("Database"), .work, "cylinder.split.1x2.fill"),
    .init("server", words("Server"), .work, "server.rack"),
    .init("robot", words("Robot"), .work, "cpu.fill"),
    .init("rocket", words("Rocket"), .work, "paperplane.fill"),
    .init("chart", words("Chart"), .work, "chart.bar.fill"),
    .init("calendar", words("Calendar"), .work, "calendar"),
    .init("clock", words("Clock"), .work, "clock.fill"),
    .init("idea", words("Idea"), .work, "lightbulb.fill"),
    .init("briefcase", words("Briefcase"), .work, "briefcase.fill"),
    .init("wallet", words("Wallet"), .living, "wallet.bifold.fill"),
    .init("cart", words("Cart"), .living, "cart.fill"),
    .init("calculator", words("Calculator"), .work, "plus.forwardslash.minus"),
    .init("microscope", words("Microscope"), .work, "microbe.fill"),
    .init("flask", words("Flask"), .work, "flask.fill"),
    .init("toolbox", words("Toolbox"), .work, "wrench.and.screwdriver.fill"),
    .init("lock", words("Lock"), .work, "lock.fill"),
    .init("crown", words("Crown"), .play, "crown.fill"),
    .init("gem", words("Gem"), .play, "diamond.fill"),
    .init("mail", words("Mail"), .work, "envelope.fill"),
    .init("parcel", words("Parcel"), .living, "shippingbox.fill"),
    .init("star", words("Star"), .nature, "star.fill"),
    .init("heart", words("Heart"), .living, "heart.fill"),
    .init("flag", words("Flag"), .places, "flag.fill"),
  ]
}

extension ProjectColor {
  var title: String {
    switch self {
    case .red: words("Red")
    case .orange: words("Orange")
    case .yellow: words("Yellow")
    case .green: words("Green")
    case .cyan: words("Cyan")
    case .blue: words("Blue")
    case .purple: words("Purple")
    case .pink: words("Pink")
    }
  }
  var paint: Paint {
    switch self {
    case .red: Paint(light: 0xE0252F, dark: 0xFF5A5F)
    case .orange: Paint(light: 0xD96500, dark: 0xFF9A3D)
    case .yellow: Paint(light: 0xB98900, dark: 0xFFD23F)
    case .green: Paint(light: 0x0E9445, dark: 0x3DDC78)
    case .cyan: Paint(light: 0x0089A0, dark: 0x3FD6E8)
    case .blue: Paint(light: 0x0A6CF0, dark: 0x5AA9FF)
    case .purple: Paint(light: 0x7C3AED, dark: 0xB98CFF)
    case .pink: Paint(light: 0xD9267D, dark: 0xFF7AB8)
    }
  }
}

extension Kind {
  var title: String {
    switch self {
    case .add: words("Something new")
    case .fix: words("A fix")
    case .polish: words("Polish")
    case .study: words("To find out")
    }
  }
  fileprivate var glyph: Glyph {
    switch self {
    case .add: .add
    case .fix: .change
    case .polish: .polish
    case .study: .search
    }
  }
  fileprivate var color: ProjectColor {
    switch self {
    case .add: .green
    case .fix: .red
    case .polish: .purple
    case .study: .blue
    }
  }
}

/// A square that is told from the others by its color and what stands on it.
private struct Tile<Content: View>: View {
  let paint: Paint?
  let size: CGFloat
  @ViewBuilder let content: Content

  var body: some View {
    content.keepsInShape()
      .foregroundStyle(
        paint == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(Ink(isOnButton: true))
      )
      .frame(width: size, height: size)
      .background(
        paint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.primary.opacity(0.14)),
        in: .rect(cornerRadius: size * 0.31)
      )
  }
}

/// What a project is told by: the image chosen for it, or its first letter until there is one.
struct ProjectMark: View {
  let name: String
  let look: ProjectLook?
  var size: CGFloat = 32

  init(_ project: Project?, size: CGFloat = 32) {
    self.init(name: project?.name ?? "", look: project?.look, size: size)
  }
  init(name: String, look: ProjectLook?, size: CGFloat) {
    self.name = name
    self.look = look
    self.size = size
  }

  var body: some View {
    Tile(paint: look?.color.paint, size: size) {
      // One that a newer app knows is not here.
      if let mark = look.flatMap({ Mark.named($0.icon) }) {
        Icon(mark, size: size * 0.64)
      } else {
        Text(name.prefix(1)).font(.system(size: size * 0.5))
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(name)
  }
}

/// What sort of work a proposal is.
struct KindMark: View {
  let kind: Kind?

  var body: some View {
    Tile(paint: kind?.color.paint, size: 32) { Icon(kind?.glyph ?? .words, size: 20) }
      .accessibilityHidden(true)
  }
}
