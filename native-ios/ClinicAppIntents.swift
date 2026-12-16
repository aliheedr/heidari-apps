import Foundation
import AppIntents

@available(iOS 16.0, *)
struct OpenClinicTodayIntent: AppIntent {
    static var title: LocalizedStringResource = "نوبت‌های امروز مطب"
    static var description = IntentDescription("باز کردن مستقیم صفحه امروز و نوبت‌های مطب دکتر محسن حیدری")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ClinicNativeExperience.shared.handleShortcut(type: "clinic.today")
        return .result()
    }
}

@available(iOS 16.0, *)
struct OpenClinicBookingIntent: AppIntent {
    static var title: LocalizedStringResource = "نوبت‌دهی مطب"
    static var description = IntentDescription("باز کردن سریع بخش رزرو یا ثبت نوبت مطب دکتر محسن حیدری")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ClinicNativeExperience.shared.handleShortcut(type: "clinic.booking")
        return .result()
    }
}

@available(iOS 16.0, *)
struct OpenClinicRecordsIntent: AppIntent {
    static var title: LocalizedStringResource = "پرونده‌های مطب"
    static var description = IntentDescription("باز کردن سریع پرونده‌ها و مدیریت بیماران")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ClinicNativeExperience.shared.handleShortcut(type: "clinic.records")
        return .result()
    }
}

@available(iOS 17.0, *)
struct ClinicAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenClinicTodayIntent(),
            phrases: [
                "نوبت‌های امروز در \(.applicationName)",
                "باز کردن \(.applicationName)"
            ],
            shortTitle: "نوبت‌های امروز",
            systemImageName: "sun.max.fill"
        )
        AppShortcut(
            intent: OpenClinicBookingIntent(),
            phrases: [
                "نوبت جدید در \(.applicationName)",
                "رزرو نوبت در \(.applicationName)"
            ],
            shortTitle: "نوبت جدید",
            systemImageName: "calendar.badge.plus"
        )
        AppShortcut(
            intent: OpenClinicRecordsIntent(),
            phrases: [
                "پرونده‌ها در \(.applicationName)"
            ],
            shortTitle: "پرونده‌ها",
            systemImageName: "person.2.fill"
        )
    }
}
