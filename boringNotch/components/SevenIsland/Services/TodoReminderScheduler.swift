import Combine
import Foundation

@MainActor
final class TodoReminderScheduler {
    private let store: TodoStore
    private let present: (TodoItem) -> Bool
    private var itemsObservation: AnyCancellable?
    private var timer: Timer?

    var isSuspended = false {
        didSet {
            if isSuspended != oldValue { refresh() }
        }
    }

    init(store: TodoStore, present: @escaping (TodoItem) -> Bool) {
        self.store = store
        self.present = present
        itemsObservation = store.$items.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.refresh()
        }
    }

    deinit {
        timer?.invalidate()
    }

    func refresh() {
        timer?.invalidate()
        timer = nil
        guard !isSuspended,
              let next = store.items.lazy.compactMap({ item in
                  item.pendingReminderDate.map { (item: item, date: $0) }
              }).min(by: { $0.date < $1.date }) else { return }

        let now = Date.now
        if next.date <= now, present(next.item) {
            store.markReminded(next.item.id, at: now)
            return
        }

        let fireDate = next.date > now ? next.date : now.addingTimeInterval(1)
        let timer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}
