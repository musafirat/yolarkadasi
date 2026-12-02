import SwiftUI
import WidgetKit

struct QuickEntry: TimelineEntry {
    let date: Date
}

struct QuickProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickEntry { QuickEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (QuickEntry) -> Void) {
        completion(QuickEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickEntry>) -> Void) {
        completion(Timeline(entries: [QuickEntry(date: .now)], policy: .never))
    }
}

/// Ana ekranda tek dokunuşla eve ya da işe rota.
struct QuickDestinationsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuickDestinations", provider: QuickProvider()) { _ in
            QuickDestinationsView()
        }
        .configurationDisplayName("Hızlı rota")
        .description("Tek dokunuşla eve ya da işe.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct QuickDestinationsView: View {
    @Environment(\.widgetFamily) private var family

    private let homeURL = URL(string: "yolarkadasi://home")!
    private let workURL = URL(string: "yolarkadasi://work")!

    var body: some View {
        Group {
            if family == .systemSmall {
                tile("Eve git", systemImage: "house.fill")
                    .widgetURL(homeURL)
            } else {
                HStack(spacing: 12) {
                    Link(destination: homeURL) { tile("Eve git", systemImage: "house.fill") }
                    Link(destination: workURL) { tile("İşe git", systemImage: "briefcase.fill") }
                }
            }
        }
        .containerBackground(for: .widget) { brandBlue }
    }

    private func tile(_ title: String, systemImage: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage).font(.largeTitle)
            Text(title).font(.headline)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
