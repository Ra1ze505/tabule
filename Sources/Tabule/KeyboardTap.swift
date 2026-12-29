import AppKit
import TabuleCore

struct KeyRepeatTiming {
    let delay: Duration
    let interval: Duration

    // macOS stores both keyboard preferences in 1/60 s ticks, independent
    // of the refresh rate of the display. Read them for each new hold.
    static var system: Self {
        let defaults = UserDefaults.standard
        return Self(
            initialTicks: defaults.string(forKey: "InitialKeyRepeat").flatMap(Int.init),
            intervalTicks: defaults.string(forKey: "KeyRepeat").flatMap(Int.init)
        )
    }

    init(initialTicks: Int?, intervalTicks: Int?) {
        delay = .seconds(Double(max(0, initialTicks ?? 25)) / 60)
        // A zero tick interval must not spin the main actor.
        interval = .seconds(Double(max(1, intervalTicks ?? 6)) / 60)
    }
}

@MainActor
final class KeyboardTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var keyboard = Keyboard()
    private var pendingIntents = [Intent]()
    private var repeatTask: Task<Void, Never>?
    private let timing: () -> KeyRepeatTiming
    var onIntent: ((Intent) -> Void)?
    var onRepeat: ((Direction) -> Bool)?
    var active: Bool { port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }
    var switching: Bool { keyboard.switching }

    init(timing: @escaping () -> KeyRepeatTiming = { .system }) {
        self.timing = timing
    }

    func start() -> Bool {
        if active { return true }
        stop()
        let events: CGEventMask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(0) {
            $0 | (1 << $1.rawValue)
        }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<KeyboardTap>.fromOpaque(context).takeUnretainedValue()
            let consumed = MainActor.assumeIsolated { owner.receive(type, event) }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: events, callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }
        self.source = source
        self.port = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return active
    }

    func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            cancelSelection()
            keyboard = Keyboard()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        let flags = event.flags
        let input = KeyInput(UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)),
                             type == .flagsChanged ? .flags : (type == .keyUp ? .up : .down),
                             command: flags.contains(.maskCommand), shift: flags.contains(.maskShift),
                             otherModifier: !flags.intersection([.maskAlternate, .maskControl]).isEmpty,
                             repeated: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        return handle(input)
    }

    func handle(_ input: KeyInput) -> Bool {
        let previous = keyboard.repeatDirection
        let result = keyboard.handle(input)
        if previous != keyboard.repeatDirection ||
            (input.code == 48 && input.phase == .down && !input.repeated && keyboard.switching) {
            scheduleRepeat(keyboard.repeatDirection)
        }
        if !result.intents.isEmpty {
            // Never wait on window enumeration or screen capture in the event callback.
            if pendingIntents.isEmpty {
                DispatchQueue.main.async { [weak self] in self?.deliverPendingIntents() }
            }
            pendingIntents.append(contentsOf: result.intents)
        }
        return result.consume
    }

    func deliverPendingIntents() {
        let intents = pendingIntents
        pendingIntents.removeAll()
        for intent in intents { onIntent?(intent) }
    }

    private func scheduleRepeat(_ direction: Direction?) {
        repeatTask?.cancel()
        repeatTask = nil
        guard let direction else { return }
        repeatTask = Task { [weak self, timing] in
            guard !Task.isCancelled else { return }
            let rate = timing()
            let clock = ContinuousClock()
            var deadline = clock.now + rate.delay
            try? await clock.sleep(until: deadline, tolerance: .zero)
            guard !Task.isCancelled else { return }
            self?.keyboard.beginRepeating()
            while !Task.isCancelled, self?.onRepeat?(direction) == true {
                // Keep the cadence through normal scheduling jitter, but never
                // replay a backlog of moves after a main-thread stall.
                deadline += rate.interval
                let now = clock.now
                if deadline < now + rate.interval / 2 { deadline = now + rate.interval }
                try? await clock.sleep(until: deadline, tolerance: .zero)
            }
        }
    }

    func commitSelection() {
        guard switching else { return }
        finishSelection(.commit)
    }

    func cancelSelection() {
        finishSelection(.cancel)
    }

    private func finishSelection(_ intent: Intent) {
        scheduleRepeat(nil)
        pendingIntents.removeAll()
        keyboard.finish()
        onIntent?(intent)
    }

    func stop() {
        scheduleRepeat(nil)
        pendingIntents.removeAll()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port { CFMachPortInvalidate(port) }
        port = nil
        source = nil
        keyboard = Keyboard()
    }
}

/// Monitor focus even when switching between two windows of the same application.
@MainActor
final class FocusObserver {
    private var observer: AXObserver?
    private var pid: pid_t?
    var onChange: (() -> Void)?

    func watch(_ next: pid_t?) {
        guard pid != next else { return }
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        pid = nil
        observer = nil
        guard let next, next != getpid() else { return }
        var result: AXObserver?
        let status = AXObserverCreate(next, { _, _, _, context in
            guard let context else { return }
            let owner = Unmanaged<FocusObserver>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { owner.onChange?() }
        }, &result)
        guard status == .success, let result else { return }
        let app = AXUIElementCreateApplication(next)
        AXUIElementSetMessagingTimeout(app, 0.045)
        for notification in [kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification] {
            _ = AXObserverAddNotification(result, app, notification as CFString,
                                          Unmanaged.passUnretained(self).toOpaque())
        }
        pid = next
        observer = result
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(result), .commonModes)
    }
}
