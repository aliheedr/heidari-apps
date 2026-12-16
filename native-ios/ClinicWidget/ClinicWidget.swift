import WidgetKit
import SwiftUI

struct ClinicWidgetConfig {
    static let appTitle = "__APP_TITLE__"
    static let urlScheme = "__URL_SCHEME__"
    static let isStaff = __IS_STAFF__
}

struct ClinicWidgetSnapshot: Codable {
    let todayCount: Int
    let pendingCount: Int
    let nextPatient: String
    let nextTime: String
    let updatedAt: String
}

struct ClinicWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: ClinicWidgetSnapshot?
    let jalaliDay: String
    let jalaliDate: String
    let shiftStatus: String
    let isOpenNow: Bool
}

struct ClinicWidgetProvider: TimelineProvider {
    private let suiteName = "group.ir.drmohsenheidari.clinic"
    private let storageKey = "clinic_widget_snapshot_v1"

    func placeholder(in context: Context) -> ClinicWidgetEntry {
        makeEntry(for: Date(), snapshot: ClinicWidgetSnapshot(
            todayCount: 12,
            pendingCount: 2,
            nextPatient: "نوبت بعدی مطب",
            nextTime: "۱۶:۳۰",
            updatedAt: "امروز"
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (ClinicWidgetEntry) -> Void) {
        completion(makeEntry(for: Date(), snapshot: loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ClinicWidgetEntry>) -> Void) {
        let now = Date()
        let entry = makeEntry(for: now, snapshot: loadSnapshot())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func loadSnapshot() -> ClinicWidgetSnapshot? {
        let store = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
        guard let data = store.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(ClinicWidgetSnapshot.self, from: data) else {
            return nil
        }
        return decoded
    }

    private func makeEntry(for date: Date, snapshot: ClinicWidgetSnapshot?) -> ClinicWidgetEntry {
        var cal = Calendar(identifier: .persian)
        let tehran = TimeZone(identifier: "Asia/Tehran") ?? .current
        cal.timeZone = tehran
        cal.locale = Locale(identifier: "fa_IR")

        let dayFmt = DateFormatter()
        dayFmt.calendar = cal
        dayFmt.locale = Locale(identifier: "fa_IR")
        dayFmt.timeZone = tehran
        dayFmt.dateFormat = "EEEE"

        let dateFmt = DateFormatter()
        dateFmt.calendar = cal
        dateFmt.locale = Locale(identifier: "fa_IR")
        dateFmt.timeZone = tehran
        dateFmt.dateFormat = "d MMMM"

        let comps = cal.dateComponents([.weekday, .hour, .minute], from: date)
        let weekday = comps.weekday ?? 1 // 1=Sun, 5=Thu, 6=Fri, 7=Sat
        let mins = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let isWorkday = (weekday != 5 && weekday != 6) // Sat..Wed
        let isOpen = isWorkday && mins >= (16 * 60 + 30) && mins < (20 * 60)

        let statusText: String
        if isOpen {
            statusText = "مطب باز است · تا ۲۰:۰۰"
        } else if isWorkday && mins < (16 * 60 + 30) {
            statusText = "شروع شیفت امروز: ۱۶:۳۰"
        } else {
            statusText = "شیفت عصر · شنبه تا چهارشنبه"
        }

        return ClinicWidgetEntry(
            date: date,
            snapshot: snapshot,
            jalaliDay: dayFmt.string(from: date),
            jalaliDate: dateFmt.string(from: date),
            shiftStatus: statusText,
            isOpenNow: isOpen
        )
    }
}

private extension View {
    @ViewBuilder
    func clinicWidgetSurface() -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(.fill.tertiary, for: .widget)
        } else {
            self.padding().background(Color(UIColor.systemBackground))
        }
    }
}

struct ClinicSummaryWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: ClinicWidgetEntry

    private let brandGreen = Color(red: 0.07, green: 0.24, blue: 0.20)
    private let accentGold = Color(red: 0.83, green: 0.69, blue: 0.22)

    private var deepLinkURL: URL? {
        URL(string: "\(ClinicWidgetConfig.urlScheme)://today")
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text(ClinicWidgetConfig.appTitle)
                        .font(.caption2.bold())
                        .lineLimit(1)
                    if let snap = entry.snapshot, ClinicWidgetConfig.isStaff {
                        Text("امروز: \(snap.todayCount) نوبت")
                            .font(.caption)
                    } else {
                        Text("\(entry.jalaliDay) \(entry.jalaliDate)")
                            .font(.caption)
                    }
                    Text(entry.shiftStatus)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .environment(\.layoutDirection, .rightToLeft)

            case .systemMedium:
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: ClinicWidgetConfig.isStaff ? "stethoscope" : "cross.case.fill")
                                .font(.caption.bold())
                                .foregroundStyle(brandGreen)
                            Text(ClinicWidgetConfig.appTitle)
                                .font(.caption.bold())
                                .foregroundStyle(brandGreen)
                                .lineLimit(1)
                        }
                        Text("\(entry.jalaliDay)، \(entry.jalaliDate)")
                            .font(.headline)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Circle()
                                .fill(entry.isOpenNow ? Color.green : accentGold)
                                .frame(width: 7, height: 7)
                            Text(entry.shiftStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    VStack(spacing: 4) {
                        if let snap = entry.snapshot, ClinicWidgetConfig.isStaff {
                            Text("\(snap.todayCount)")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .foregroundStyle(brandGreen)
                            Text("نوبت امروز")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if snap.pendingCount > 0 {
                                Text("\(snap.pendingCount) منتظر")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color.red.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.red)
                            }
                        } else {
                            Image(systemName: ClinicWidgetConfig.isStaff ? "calendar.badge.clock" : "calendar.badge.plus")
                                .font(.title2)
                                .foregroundStyle(brandGreen)
                            Text(ClinicWidgetConfig.isStaff ? "باز کردن پنل" : "رزرو نوبت")
                                .font(.caption2.bold())
                                .foregroundStyle(brandGreen)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(brandGreen.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .environment(\.layoutDirection, .rightToLeft)

            default:
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: ClinicWidgetConfig.isStaff ? "stethoscope" : "cross.case.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(brandGreen)
                        Spacer()
                        if let snap = entry.snapshot, snap.pendingCount > 0, ClinicWidgetConfig.isStaff {
                            Text("\(snap.pendingCount)")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.red, in: Capsule())
                                .foregroundStyle(.white)
                        } else {
                            Circle()
                                .fill(entry.isOpenNow ? Color.green : accentGold)
                                .frame(width: 8, height: 8)
                        }
                    }
                    Spacer()
                    if let snap = entry.snapshot, ClinicWidgetConfig.isStaff {
                        Text("\(snap.todayCount)")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(brandGreen)
                        Text("نوبت‌های امروز")
                            .font(.caption.bold())
                    } else {
                        Text(entry.jalaliDay)
                            .font(.caption.bold())
                            .foregroundStyle(brandGreen)
                        Text(entry.jalaliDate)
                            .font(.headline)
                            .lineLimit(1)
                    }
                    Text(entry.shiftStatus)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .environment(\.layoutDirection, .rightToLeft)
            }
        }
        .widgetURL(deepLinkURL)
        .clinicWidgetSurface()
    }
}

@main
struct ClinicSummaryWidget: Widget {
    let kind: String = "ClinicSummaryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ClinicWidgetProvider()) { entry in
            ClinicSummaryWidgetView(entry: entry)
        }
        .configurationDisplayName(ClinicWidgetConfig.appTitle)
        .description("نمایش سریع تاریخ امروز، وضعیت شیفت مطب و دسترسی یک‌لمسی به اپلیکیشن")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
