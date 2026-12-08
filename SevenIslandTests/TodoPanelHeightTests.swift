import AppKit
import SwiftUI
@testable import Seven_Island

@main
@MainActor
enum TodoPanelHeightTests {
    static func main() {
        let testDomain = "TodoPanelHeightTests"
        UserDefaults.standard.removePersistentDomain(forName: testDomain)
        defer { UserDefaults.standard.removePersistentDomain(forName: testDomain) }

        NSApplication.shared.setActivationPolicy(.accessory)
        testTimeWheelClicks()
        testEditingClockOpensPopover()
        let vm = BoringViewModel()
        vm.coordinator.currentView = .todo
        vm.coordinator.firstLaunch = false

        let panel = BoringNotchSkyLightWindow(viewModel: vm)
        precondition(panel.animationBehavior == .none, "Keyboard focus handoff keeps SwiftUI in charge of the panel animation")
        panel.setFrameOrigin(NSPoint(x: -2048, y: -2048))
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        defer { panel.close() }

        let store = TodoStore.shared
        store.add("待办面板高度测试")

        vm.toggleTabFromShortcut(.todo)
        settle()
        let shortHeight = vm.notchSize.height
        precondition(vm.notchState == .open && shortHeight < openNotchSize.height)

        for pause in [0.04, 0.10, 0.18, 0.42] {
            reopenTodo(vm, after: pause)
            expectHeight(shortHeight, in: vm)
            precondition(vm.isTextInputFocused, "The active Todo composer takes keyboard focus")
        }

        vm.isPinnedOpen = true
        vm.toggleTabFromShortcut(.music)
        settle()
        expectHeight(openNotchSize.height, in: vm)
        vm.toggleTabFromShortcut(.todo)
        settle()
        expectHeight(shortHeight, in: vm)

        for index in 1...16 {
            store.add("待办面板高度测试第 \(index) 项")
        }
        settle()
        let longHeight = vm.notchSize.height
        precondition(longHeight > openNotchSize.height && longHeight <= sevenIslandFeatureNotchHeight)
        reopenTodo(vm, after: 0.10)
        expectHeight(longHeight, in: vm)

        let reminderID = store.add("待办提醒展示测试")!
        let reminder = store.items.first { $0.id == reminderID }!
        vm.close()
        precondition(vm.showTodoReminder(for: reminder))
        settle(2)
        precondition(vm.notchState == .open && vm.todoReminderID == nil,
                     "The Todo view consumes the reminder and keeps the expanded panel visible")
        precondition(!vm.isTextInputFocused, "A reminder opening keeps the current app's keyboard focus")
        store.delete(reminderID)

        print("TodoPanelHeightTests passed")
    }

    private static func testTimeWheelClicks() {
        var hour = 12
        var minute = 30
        var animatedHour = false
        var animatedMinute = false
        let hours = Binding(get: { hour }, set: { value, transaction in
            hour = value
            animatedHour = transaction.animation != nil
        })
        let minutes = Binding(get: { minute }, set: { value, transaction in
            minute = value
            animatedMinute = transaction.animation != nil
        })
        let host = NSHostingView(rootView: HStack {
            TodoTimeWheel(selection: hours, values: 0..<24, label: "小时")
            TodoTimeWheel(selection: minutes, values: 0..<60, label: "分钟")
        })
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 120),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        settle(0.1)

        func inputs(in view: NSView) -> [TodoTimeWheelInputView] {
            if let input = view as? TodoTimeWheelInputView { return [input] }
            return view.subviews.flatMap { inputs(in: $0) }
        }

        func click(_ input: TodoTimeWheelInputView, row: Int) {
            let y = (CGFloat(row) + 0.5) * TodoTimeWheelInputView.rowHeight
            let location = input.convert(CGPoint(x: 4, y: y), to: nil)
            let inParent = host.superview?.convert(location, from: nil) ?? location
            precondition(host.hitTest(inParent) === input, "The whole number row routes the click to the wheel")
            let event = NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                           clickCount: 1, pressure: 1)!
            precondition(input.acceptsFirstMouse(for: event))
            input.mouseDown(with: event)
        }

        let wheels = inputs(in: host)
        let hourWheel = wheels.first { $0.values == 0..<24 }!
        let minuteWheel = wheels.first { $0.values == 0..<60 }!
        click(hourWheel, row: 4)
        precondition(hour == 14 && minute == 30, "Clicking the hour row updates the hour immediately")
        click(minuteWheel, row: 1)
        precondition(hour == 14 && minute == 29, "Clicking the minute row updates the minute immediately")
        let shouldAnimate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        precondition(animatedHour == shouldAnimate && animatedMinute == shouldAnimate,
                     "Clicking a visible number uses the system's motion preference")
        minute = 0
        click(minuteWheel, row: 1)
        precondition(minute == 0, "Clicking a blank row keeps the current selection")
    }

    private static func testEditingClockOpensPopover() {
        let store = TodoStore.shared
        let id = store.add("编辑时钟测试")!
        defer { store.delete(id) }
        let actionsID = store.add("右侧滑动操作测试")!
        defer { store.delete(actionsID) }
        let vm = BoringViewModel()
        vm.coordinator.firstLaunch = false
        vm.coordinator.currentView = .todo
        vm.open()

        let inset: CGFloat = 10
        let host = NSHostingView(rootView: TodoView(
            compactContentHeight: 170,
            presentation: .init(expansionCycle: vm.expansionCycle, tabSelectionCycle: vm.coordinator.tabSelectionCycle),
            scope: .constant(TodoListScope()), calendarWeek: .constant(nil)
        ).environmentObject(vm).padding(inset))
        let panel = EditingTestPanel(contentRect: CGRect(x: -2200, y: -2200, width: 620, height: 180),
                                     styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        vm.panelWindow = panel
        panel.makeKeyAndOrderFront(nil)
        defer { panel.close() }
        settle()

        let firstRowCenter = host.bounds.height - 93
        let buttonWidth: CGFloat = 20
        let revealedWidth: CGFloat = 84
        let trailingButtonX = host.bounds.width - inset - sevenIslandRowInset - buttonWidth / 2
        let actionsRightEdge = trailingButtonX - buttonWidth / 2 - sevenIslandRowInset
        let edit = CGPoint(x: actionsRightEdge - revealedWidth + 6 + buttonWidth / 2, y: firstRowCenter)
        let more = CGPoint(x: trailingButtonX, y: firstRowCenter)
        let delete = CGPoint(x: actionsRightEdge - 6 - 13, y: firstRowCenter)
        let completion = CGPoint(x: inset + sevenIslandRowInset + sevenIslandRowIconWidth / 2, y: firstRowCenter)

        click(more, in: panel)
        settle()
        click(completion, in: panel)
        settle()
        precondition(store.items.first { $0.id == actionsID }?.isCompleted == true,
                     "The completion button stays at its original position while the actions are open")
        store.toggleCompletion(for: actionsID)
        settle()
        click(delete, in: panel)
        settle()
        precondition(store.items.contains { $0.id == actionsID }, "The revealed delete button asks for confirmation")
        click(more, in: panel)
        settle()
        click(more, in: panel)
        settle()
        click(delete, in: panel)
        settle()
        precondition(store.items.contains { $0.id == actionsID }, "Toggling the fixed more button clears confirmation")
        click(delete, in: panel)
        settle()
        precondition(!store.items.contains { $0.id == actionsID }, "The reopened delete button confirms deletion")

        click(more, in: panel)
        settle()
        click(edit, in: panel)
        settle()
        precondition(vm.isTextInputFocused, "The revealed edit button opens the editor")
        panel.makeFirstResponder(nil)
        settle(0.1)

        let clockX = trailingButtonX - buttonWidth - sevenIslandRowSpacing
        click(CGPoint(x: clockX, y: firstRowCenter), in: panel)
        settle()
        let controls = NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(descendants)
        let datePicker = controls.first { $0 is NSDatePicker }
        precondition(datePicker != nil, "The edit clock opens its date picker after the title loses focus")
        let popoverControls = datePicker?.window?.contentView.map { descendants(of: $0) } ?? []
        precondition(popoverControls.filter { $0 is TodoTimeWheelInputView }.count == 2,
                     "The edit popover includes both time wheels")
    }

    private final class EditingTestPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private static func descendants(of view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants)
    }

    private static func click(_ point: CGPoint, in window: NSWindow) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            NSApp.postEvent(event, atStart: false)
        }
        let deadline = Date.now.addingTimeInterval(0.1)
        while let event = NSApp.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
        }
    }

    private static func reopenTodo(_ vm: BoringViewModel, after delay: TimeInterval) {
        vm.toggleTabFromShortcut(.todo)
        precondition(vm.notchState == .closed, "The same shortcut closes Todo")
        settle(delay)
        vm.toggleTabFromShortcut(.todo)
        settle()
    }

    private static func expectHeight(_ expected: CGFloat, in vm: BoringViewModel) {
        precondition(vm.notchState == .open && abs(vm.notchSize.height - expected) < 1,
                     "Expected an open panel at \(expected) points, got \(vm.notchState) at \(vm.notchSize.height) points")
    }

    private static func settle(_ duration: TimeInterval = 0.55) {
        RunLoop.current.run(until: Date.now.addingTimeInterval(duration))
    }
}
