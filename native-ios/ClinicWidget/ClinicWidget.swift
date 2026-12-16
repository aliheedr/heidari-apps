import WidgetKit
import SwiftUI

struct ClinicWidgetSnapshot: Codable {
    let todayCount: Int
    let pendingCount: Int
    let nextPatient: String
    let nextTime: String
    let updatedAt: String

    static let placeholder = ClinicWidgetSnapshot(
        todayCount: 12,
        pendingCount: 3,
        nextPatient: "نوبت بعدی مطب",
        nextTime: "۱۶:۳۰",
        updatedAt: "امروز"
    )
}

struct ClinicWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: ClinicWidgetSnapshot
}

struct ClinicWidgetProvider: TimelineProvider {
    private let suiteName = "group.ir.drmohsenheidari.clinic"
    private let storageKey = "clinic_widget_snapshot_v1"

    func placeholder(in context: Context) -> ClinicWidgetEntry {
        ClinicWidgetEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (ClinicWidgetEntry) -> Void) {
        completion(ClinicWidgetEntry(date: Date(), snapshot: loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ClinicWidgetEntry>) -> Void) {
        let entry = ClinicWidgetEntry(date: Date(), snapshot: loadSnapshot())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func loadSnapshot() -> ClinicWidgetSnapshot {
        let store = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
        guard let data = store.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(ClinicWidgetSnapshot.self, from: data) else {
            return .placeholder
        }
        return decoded
    }
}

struct ClinicSummaryWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: ClinicWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .trailing, spacing: 2) {
                    Text("مطب دکتر حیدری")
                        .font(.caption2.bold())
                    Text("امروز: \(entry.snapshot.todayCount) نوبت")
                        .font(.caption)
                    Text("بعدی: \(entry.snapshot.nextTime)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .environment(\.layoutDirection, .rightToLeft)

            case .systemMedium:
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("مطب دکتر محسن حیدری", systemImage: "stethoscope")
                            .font(.caption.bold())
                            .foregroundStyle(Color(red: 0.07, green: 0.24, blue: 0.20))
                        Text(entry.snapshot.nextPatient)
                            .font(.headline)
                            .lineLimit(1)
                        Text("نوبت بعدی: \(entry.snapshot.nextTime)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(spacing: 6) {
                        Text("\(entry.snapshot.todayCount)")
                            .font(.title.bold())
                            .foregroundStyle(Color(red: 0.07, green: 0.24, blue: 0.20))
                        Text("نوبت امروز")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if entry.snapshot.pendingCount > 0 {
                            Text("\(entry.snapshot.pendingCount) منتظر")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.red.opacity(0.14), in: Capsule())
                                .foregroundStyle(.red)
                        }
                    }
                }
                .environment(\.layoutDirection, .rightToLeft)

            default:
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "stethoscope")
                            .foregroundStyle(Color(red: 0.07, green: 0.24, blue: 0.20))
                        Spacer()
                        if entry.snapshot.pendingCount > 0 {
                            Text("\(entry.snapshot.pendingCount)")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.red, in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                    Spacer()
                    Text("\(entry.snapshot.todayCount)")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.07, green: 0.24, blue: 0.20))
                    Text("نوبت‌های امروز")
                        .font(.caption.bold())
                    Text("بعدی: \(entry.snapshot.nextTime)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .environment(\.layoutDirection, .rightToLeft)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct ClinicSummaryWidget: Widget {
    let kind: String = "ClinicSummaryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ClinicWidgetProvider()) { entry in
            ClinicSummaryWidgetView(entry: entry)
        }
        .configurationDisplayName("مطب دکتر محسن حیدری")
        .description("نمایش سریع نوبت‌های امروز و درخواست‌های منتظر روی صفحه اصلی و قفل آیفون")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
