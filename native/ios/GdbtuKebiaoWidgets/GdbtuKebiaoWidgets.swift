import WidgetKit
import SwiftUI

private let appGroupId = "group.fun.arousx.gdbtukebiao"

struct WidgetCourseItem: Decodable, Identifiable {
    var id: String { "\(name)-\(time)" }
    let name: String
    let room: String
    let time: String
    let periodLabel: String
}

struct ScheduleEntry: TimelineEntry {
    let date: Date
    let header: String
    let badge: String
    let nextTitle: String
    let nextRoom: String
    let nextTime: String
    let items: [WidgetCourseItem]
}

struct ScheduleProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScheduleEntry {
        ScheduleEntry(
            date: Date(),
            header: "GClass 课刻",
            badge: "下一节课",
            nextTitle: "前端开发技术",
            nextRoom: "明辨楼302",
            nextTime: "08:00 - 09:40 · 1-2节",
            items: []
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ScheduleEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScheduleEntry>) -> Void) {
        let entry = loadEntry()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func loadEntry() -> ScheduleEntry {
        let defaults = UserDefaults(suiteName: appGroupId)
        let header = defaults?.string(forKey: "widget_header") ?? "GClass 课刻"
        let badge = defaults?.string(forKey: "widget_next_badge") ?? "未同步"
        let nextTitle = defaults?.string(forKey: "widget_next_title") ?? "点我导入课表"
        let nextRoom = defaults?.string(forKey: "widget_next_room") ?? "首次登录自动同步"
        let nextTime = defaults?.string(forKey: "widget_next_time") ?? "之后离线秒开"
        let listJson = defaults?.string(forKey: "widget_list_json") ?? "[]"

        var items: [WidgetCourseItem] = []
        if let data = listJson.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([WidgetCourseItem].self, from: data) {
            items = decoded
        }

        return ScheduleEntry(
            date: Date(),
            header: header,
            badge: badge,
            nextTitle: nextTitle,
            nextRoom: nextRoom,
            nextTime: nextTime,
            items: items
        )
    }
}

struct GdbtuWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    var entry: ScheduleEntry

    var body: some View {
        switch family {
        case .systemSmall:
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.badge)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.2))
                    .clipShape(Capsule())
                    .foregroundColor(.white)

                Text(entry.nextTitle)
                    .font(.headline.bold())
                    .foregroundColor(.white)
                    .lineLimit(2)

                Spacer(minLength: 2)

                Text(entry.nextRoom)
                    .font(.caption.bold())
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(1)

                Text(entry.nextTime)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(1)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(for: .widget) {
                LinearGradient(
                    colors: [Color(red: 0.10, green: 0.21, blue: 0.36), Color(red: 0.15, green: 0.39, blue: 0.92)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

        default:
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.header)
                    .font(.caption.bold())
                    .foregroundColor(Color(red: 0.12, green: 0.35, blue: 0.66))
                    .lineLimit(1)

                if entry.items.isEmpty {
                    Spacer()
                    Text("暂无排课，点击查看整周课表")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Spacer()
                } else {
                    ForEach(entry.items.prefix(3)) { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name)
                                .font(.subheadline.bold())
                                .lineLimit(1)
                            Text("\(item.time) · \(item.periodLabel)  \(item.room)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(.background, for: .widget)
        }
    }
}

@main
struct GdbtuKebiaoWidgets: Widget {
    let kind: String = "GdbtuKebiaoWidgets"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScheduleProvider()) { entry in
            GdbtuWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("GClass 课刻")
        .description("在桌面直接查看下一节课或今日剩余课程")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
