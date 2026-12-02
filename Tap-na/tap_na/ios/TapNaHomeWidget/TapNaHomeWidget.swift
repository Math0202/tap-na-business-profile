import SwiftUI
import UIKit
import WidgetKit

struct TapNaEntry: TimelineEntry {
  let date: Date
  let name: String
  let title: String
  let company: String
  let qr: UIImage?
  let avatar: UIImage?
  let logo: UIImage?
  let online: Bool
}

struct TapNaProvider: TimelineProvider {
  func placeholder(in context: Context) -> TapNaEntry {
    TapNaEntry(
      date: Date(),
      name: "Name Surname",
      title: "Title",
      company: "Company",
      qr: nil,
      avatar: nil,
      logo: nil,
      online: true
    )
  }

  func getSnapshot(in context: Context, completion: @escaping (TapNaEntry) -> Void) {
    completion(loadEntry())
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<TapNaEntry>) -> Void) {
    completion(Timeline(entries: [loadEntry()], policy: .after(Date().addingTimeInterval(60 * 30))))
  }

  private func loadEntry() -> TapNaEntry {
    let defaults = UserDefaults(suiteName: "group.tapna.app")
    let name = defaults?.string(forKey: "widget_name") ?? "Tap Na"
    let title = defaults?.string(forKey: "widget_title") ?? ""
    let company = defaults?.string(forKey: "widget_company") ?? ""
    let mode = defaults?.string(forKey: "widget_qr_mode") ?? "online"
    let online = mode != "offline"
    let qrKey = online ? "widget_qr_online" : "widget_qr_offline"
    let qr =
      image(named: qrKey, defaults: defaults)
      ?? image(named: "widget_qr", defaults: defaults)
    return TapNaEntry(
      date: Date(),
      name: name.isEmpty ? "Tap Na" : name,
      title: title,
      company: company,
      qr: qr,
      avatar: image(named: "widget_avatar", defaults: defaults),
      logo: image(named: "widget_logo", defaults: defaults),
      online: online
    )
  }

  private func image(named key: String, defaults: UserDefaults?) -> UIImage? {
    if let path = defaults?.string(forKey: key), !path.isEmpty, let image = UIImage(contentsOfFile: path) {
      return image
    }
    if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.tapna.app") {
      return UIImage(contentsOfFile: group.appendingPathComponent(key).path)
    }
    return nil
  }
}

struct TapNaPalette {
  static let shell = Color(red: 18 / 255, green: 18 / 255, blue: 18 / 255)
  static let panel = Color(red: 42 / 255, green: 42 / 255, blue: 42 / 255)
  static let muted = Color(red: 161 / 255, green: 161 / 255, blue: 170 / 255)
  static let chip = Color(red: 63 / 255, green: 63 / 255, blue: 70 / 255)
}

struct QrPlate: View {
  let image: UIImage?

  var body: some View {
    Group {
      if let image {
        Image(uiImage: image)
          .resizable()
          .scaledToFit()
      } else {
        RoundedRectangle(cornerRadius: 16)
          .fill(Color.white.opacity(0.92))
          .overlay(
            Image(systemName: "qrcode")
              .font(.largeTitle)
              .foregroundColor(.black.opacity(0.45))
          )
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
  }
}

extension View {
  @ViewBuilder
  func tapNaWidgetChrome() -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      containerBackground(for: .widget) { TapNaPalette.shell }
    } else {
      background(TapNaPalette.shell)
    }
  }
}

struct TapNaQrView: View {
  var entry: TapNaEntry

  var body: some View {
    QrPlate(image: entry.qr)
      .padding(8)
      .tapNaWidgetChrome()
  }
}

struct TapNaCardView: View {
  var entry: TapNaEntry

  private var titleCompany: String {
    let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
    let company = entry.company.trimmingCharacters(in: .whitespacesAndNewlines)
    if !title.isEmpty && !company.isEmpty { return "\(title) | \(company)" }
    if !title.isEmpty { return title }
    return company
  }

  var body: some View {
    HStack(spacing: 8) {
      QrPlate(image: entry.qr)
        .frame(maxWidth: .infinity, maxHeight: .infinity)

      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 6) {
          avatarView
          logoView
          Spacer(minLength: 0)
        }

        Text(entry.name)
          .font(.system(size: 13, weight: .bold))
          .foregroundColor(.white)
          .lineLimit(1)

        if !titleCompany.isEmpty {
          Text(titleCompany)
            .font(.system(size: 10, weight: .regular))
            .foregroundColor(TapNaPalette.muted)
            .lineLimit(1)
        }

        HStack(spacing: 4) {
          chevron("<")
          chevron(">")
          Image(systemName: "qrcode.viewfinder")
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: 28, height: 28)
          Spacer(minLength: 0)
        }
        .padding(.top, 2)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
    .padding(8)
    .background(TapNaPalette.panel)
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    .padding(8)
    .tapNaWidgetChrome()
  }

  private var avatarView: some View {
    Group {
      if let avatar = entry.avatar {
        Image(uiImage: avatar)
          .resizable()
          .scaledToFill()
      } else {
        Circle().fill(Color(white: 0.25))
      }
    }
    .frame(width: 34, height: 34)
    .clipShape(Circle())
    .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
  }

  private var logoView: some View {
    Group {
      if let logo = entry.logo {
        Image(uiImage: logo)
          .resizable()
          .scaledToFit()
          .padding(3)
      } else {
        Color.clear
      }
    }
    .frame(width: 34, height: 34)
    .background(Color.white)
    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
  }

  private func chevron(_ label: String) -> some View {
    Text(label)
      .font(.system(size: 14, weight: .bold))
      .foregroundColor(.white)
      .frame(width: 28, height: 28)
      .background(TapNaPalette.chip)
      .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
  }
}

struct TapNaQrWidget: Widget {
  let kind: String = "TapNaQrWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: TapNaProvider()) { entry in
      TapNaQrView(entry: entry)
    }
    .configurationDisplayName("Tap Na QR")
    .description("QR code only. People scan this to open your profile.")
    .supportedFamilies([.systemSmall])
  }
}

struct TapNaCardWidget: Widget {
  let kind: String = "TapNaCardWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: TapNaProvider()) { entry in
      TapNaCardView(entry: entry)
    }
    .configurationDisplayName("Tap Na Card")
    .description("Landscape business card with your details and QR code.")
    .supportedFamilies([.systemMedium])
  }
}

@main
struct TapNaWidgets: WidgetBundle {
  var body: some Widget {
    TapNaQrWidget()
    TapNaCardWidget()
  }
}

#Preview("Tap Na QR", as: .systemSmall) {
  TapNaQrWidget()
}

#Preview("Tap Na Card", as: .systemMedium) {
  TapNaCardWidget()
}
