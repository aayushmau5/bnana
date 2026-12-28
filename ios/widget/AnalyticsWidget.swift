import SwiftUI
import WidgetKit

private let appGroup = "group.com.aayushmau5.bnana"
private let widgetKind = "com.aayushmau5.bnana.analytics"

enum BnanaColor {
    static let surface = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    static let border = Color.white.opacity(0.14)
    static let primary = Color(red: 10 / 255, green: 132 / 255, blue: 1)
    static let secondary = Color.orange
    static let text = Color.white
    static let muted = Color.white.opacity(0.65)
}

private struct AnalyticsSnapshot: Codable {
    let updatedAt: Date
    let totalViews: Int
    let todayViews: Int
    let dailyViews: [Int]

    enum CodingKeys: String, CodingKey {
        case updatedAt = "updated_at"
        case totalViews = "total_views"
        case todayViews = "today_views"
        case dailyViews = "daily_views"
    }
}

private struct AnalyticsEntry: TimelineEntry {
    let date: Date
    let snapshot: AnalyticsSnapshot?
}

private struct AnalyticsProvider: TimelineProvider {
    func placeholder(in context: Context) -> AnalyticsEntry {
        AnalyticsEntry(date: .now, snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (AnalyticsEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<AnalyticsEntry>) -> Void
    ) {
        completion(Timeline(entries: [loadEntry()], policy: .never))
    }

    private func loadEntry() -> AnalyticsEntry {
        guard
            let directory = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: appGroup
            ),
            let data = try? Data(contentsOf: directory.appendingPathComponent("analytics.json"))
        else {
            return AnalyticsEntry(date: .now, snapshot: nil)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        return AnalyticsEntry(
            date: .now,
            snapshot: try? decoder.decode(AnalyticsSnapshot.self, from: data)
        )
    }
}

private struct AnalyticsWidgetView: View {
    @Environment(\.widgetFamily) private var family

    let entry: AnalyticsEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemMedium:
                    MediumAnalyticsView(snapshot: snapshot)
                default:
                    SmallAnalyticsView(snapshot: snapshot)
                }
            } else {
                EmptyAnalyticsView()
            }
        }
        .containerBackground(for: .widget) {
            BnanaColor.surface
        }
    }
}

private struct SmallAnalyticsView: View {
    let snapshot: AnalyticsSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("All time")
                .font(.system(size: 11))
                .foregroundStyle(BnanaColor.text)
            Spacer()
            Text(snapshot.totalViews.formatted())
                .font(.system(size: 36).weight(.bold))
                .minimumScaleFactor(0.7)
                .foregroundStyle(BnanaColor.text)
            Text("site views")
                .font(.system(size: 12))
                .foregroundStyle(BnanaColor.muted)
            Text("Updated \(snapshot.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.system(size: 10))
                .foregroundStyle(BnanaColor.muted)
        }
    }
}

private struct MediumAnalyticsView: View {
    let snapshot: AnalyticsSnapshot

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Today")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(BnanaColor.text)
                Text(snapshot.todayViews.formatted())
                    .font(.system(size: 38).weight(.bold))
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(BnanaColor.text)
                Text("views")
                    .font(.system(size: 11))
                    .foregroundStyle(BnanaColor.muted)
                Spacer()
                Text("Updated \(snapshot.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 10))
                    .foregroundStyle(BnanaColor.muted)
            }
            .frame(maxWidth: 90, alignment: .leading)

            VStack(alignment: .leading, spacing: 9) {
                Text("Daily visits")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(BnanaColor.text)
                MovementChart(values: snapshot.dailyViews)
                Text("Last 7 days")
                    .font(.system(size: 10))
                    .foregroundStyle(BnanaColor.muted)
            }
        }
    }
}

private struct MovementChart: View {
    let values: [Int]

    var body: some View {
        GeometryReader { geometry in
            let maximum = CGFloat(max(values.max() ?? 0, 1))
            let slot = geometry.size.width / CGFloat(max(values.count, 1))
            let height = geometry.size.height
            ZStack(alignment: .bottomLeading) {
                VStack(spacing: 0) {
                    Divider().overlay(BnanaColor.border)
                    Spacer()
                    Divider().overlay(BnanaColor.border)
                    Spacer()
                    Divider().overlay(BnanaColor.border)
                }
                ForEach(values.indices, id: \.self) { index in
                    let bar = height * CGFloat(values[index]) / maximum
                    RoundedRectangle(cornerRadius: 3)
                        .fill(BnanaColor.primary)
                        .frame(width: slot * 0.70, height: bar)
                        .position(x: (CGFloat(index) + 0.5) * slot, y: height - bar / 2)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily visits")
        .accessibilityValue(values.map { $0.formatted() }.joined(separator: ", "))
    }
}

private struct EmptyAnalyticsView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("bnana.")
                .font(.system(size: 24).weight(.bold))
                .foregroundStyle(BnanaColor.text)
            Spacer()
            Text("Open bnana to load analytics.")
                .font(.system(size: 11))
                .foregroundStyle(BnanaColor.muted)
        }
    }
}

struct BnanaAnalyticsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: widgetKind, provider: AnalyticsProvider()) { entry in
            AnalyticsWidgetView(entry: entry)
        }
        .configurationDisplayName("Bnana Analytics")
        .description("The latest analytics cached by bnana.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct BnanaWidgets: WidgetBundle {
    var body: some Widget {
        BnanaAnalyticsWidget()
        LastTimeWidget()
    }
}
