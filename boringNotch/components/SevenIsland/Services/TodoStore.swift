import Combine
import Defaults
import Foundation

@MainActor
final class TodoStore: ObservableObject {
    static let shared: TodoStore = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--todo-demo"),
           let suite = UserDefaults(suiteName: "com.local.seven-island.todo-demo") {
            return TodoStore(itemsKey: .init("items", default: [], suite: suite))
        }
        #endif
        return TodoStore()
    }()

    @Published private(set) var items: [TodoItem]
    private let itemsKey: Defaults.Key<[TodoItem]>

    init(itemsKey: Defaults.Key<[TodoItem]> = .todoItems) {
        self.itemsKey = itemsKey
        items = Defaults[itemsKey]
    }

    @discardableResult
    func add(_ text: String, scheduledFor: Date? = nil, at date: Date = .now) -> UUID? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let item = TodoItem(id: UUID(), text: text, createdAt: date, completedAt: nil, scheduledFor: scheduledFor)
        save([item] + items)
        return item.id
    }

    func update(_ id: UUID, text: String, scheduledFor: Date?, at date: Date = .now) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items[index]
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { item.text = text }
        if item.scheduledFor != scheduledFor {
            item.scheduledFor = scheduledFor
            if let scheduledFor, scheduledFor > date { item.remindedAt = nil }
        }
        guard item != items[index] else { return }
        var next = items
        next[index] = item
        save(next)
    }

    func toggleCompletion(for id: UUID, at date: Date = .now) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var next = items
        next[index].completedAt = next[index].isCompleted ? nil : date
        save(next)
    }

    func markReminded(_ id: UUID, at date: Date) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              let reminderDate = items[index].pendingReminderDate, reminderDate <= date else { return }
        var next = items
        next[index].remindedAt = date
        save(next)
    }

    @discardableResult
    func move(
        _ sourceID: UUID, onto targetID: UUID, in filter: TodoFilter, groupedBy grouping: TodoDateGrouping = .creation,
        on date: Date, using calendar: Calendar
    ) -> Bool {
        guard sourceID != targetID,
              let section = sections(for: filter, groupedBy: grouping, on: date, in: calendar).first(where: { section in
                  section.items.contains { $0.id == sourceID }
              }),
              let source = section.items.first(where: { $0.id == sourceID }) else { return false }

        var group = section.items.filter { $0.isCompleted == source.isCompleted }
        guard let sourceIndex = group.firstIndex(where: { $0.id == sourceID }),
              let targetIndex = group.firstIndex(where: { $0.id == targetID }) else { return false }

        let moved = group.remove(at: sourceIndex)
        group.insert(moved, at: targetIndex)

        let groupIDs = Set(group.map(\.id))
        var ordered = items.sorted { isOrderedBefore($0, $1) }
        let slots = ordered.indices.filter { groupIDs.contains(ordered[$0].id) }
        for (index, item) in zip(slots, group) {
            ordered[index] = item
        }
        for index in ordered.indices {
            ordered[index].sortIndex = index
        }
        save(ordered)
        return true
    }

    func delete(_ id: UUID) {
        delete([id])
    }

    func delete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let next = items.filter { !ids.contains($0.id) }
        guard next.count != items.count else { return }
        save(next)
    }

    func dates(groupedBy grouping: TodoDateGrouping = .creation, in calendar: Calendar) -> [Date] {
        let dates = items.compactMap { grouping.date(for: $0) }
        return Set(dates.map { calendar.startOfDay(for: $0) }).sorted(by: >)
    }

    func dates(inWeekContaining date: Date, in calendar: Calendar) -> [Date] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return [] }
        var days: Set<Date> = []
        for item in items {
            if item.createdAt >= week.start && item.createdAt < week.end {
                days.insert(calendar.startOfDay(for: item.createdAt))
            }
            if let completedAt = item.completedAt, completedAt >= week.start && completedAt < week.end {
                days.insert(calendar.startOfDay(for: completedAt))
            }
        }
        return days.sorted(by: >)
    }

    func items(
        matching filter: TodoFilter, groupedBy grouping: TodoDateGrouping = .creation,
        on referenceDate: Date, in calendar: Calendar
    ) -> [TodoItem] {
        switch filter {
        case .today where grouping == .creation:
            let today = calendar.startOfDay(for: referenceDate)
            return items.filter { item in
                if item.createdAt >= today {
                    return calendar.isDate(item.createdAt, inSameDayAs: today)
                }
                guard let completedAt = item.completedAt else { return true }
                return calendar.isDate(completedAt, inSameDayAs: today)
            }
        case .all:
            return grouping == .creation ? items : items.filter(\.isCompleted)
        case .today:
            return items(on: referenceDate, groupedBy: grouping, in: calendar)
        case .day(let date):
            return items(on: date, groupedBy: grouping, in: calendar)
        }
    }

    private func items(on date: Date, groupedBy grouping: TodoDateGrouping, in calendar: Calendar) -> [TodoItem] {
        items.filter { item in
            guard let itemDate = grouping.date(for: item) else { return false }
            return calendar.isDate(itemDate, inSameDayAs: date)
        }
    }

    func sections(
        for filter: TodoFilter, groupedBy grouping: TodoDateGrouping = .creation,
        on referenceDate: Date, in calendar: Calendar,
        retainingOrderFor pendingCompletionIDs: Set<UUID> = []
    ) -> [TodoSection] {
        let ordered = items(matching: filter, groupedBy: grouping, on: referenceDate, in: calendar).sorted { first, second in
            let firstCompleted = first.isCompleted && !pendingCompletionIDs.contains(first.id)
            let secondCompleted = second.isCompleted && !pendingCompletionIDs.contains(second.id)
            if firstCompleted != secondCompleted { return !firstCompleted }
            return isOrderedBefore(first, second, groupedBy: grouping)
        }
        guard !ordered.isEmpty else { return [] }

        switch filter {
        case .today:
            return [TodoSection(id: .today, items: ordered)]
        case .all:
            var days: [Date: [TodoItem]] = [:]
            for item in ordered {
                guard let date = grouping.date(for: item) else { continue }
                days[calendar.startOfDay(for: date), default: []].append(item)
            }
            return days.keys.sorted(by: >).map { TodoSection(id: .day($0), items: days[$0, default: []]) }
        case .day(let day):
            let start = calendar.startOfDay(for: day)
            return [TodoSection(id: .day(start), items: ordered)]
        }
    }

    private func isOrderedBefore(_ first: TodoItem, _ second: TodoItem, groupedBy grouping: TodoDateGrouping = .creation) -> Bool {
        let firstIndex = first.sortIndex ?? -1
        let secondIndex = second.sortIndex ?? -1
        if firstIndex != secondIndex { return firstIndex < secondIndex }
        return (grouping.date(for: first) ?? first.createdAt) > (grouping.date(for: second) ?? second.createdAt)
    }

    private func save(_ next: [TodoItem]) {
        Defaults[itemsKey] = next
        items = next
    }
}
