import AppKit
import TabuleCore

extension UserDefaults {
    var previewSize: PreviewSize {
        get {
            guard let raw = object(forKey: "previewSize") as? Int else { return .large }
            return PreviewSize(rawValue: raw) ?? .large
        }
        set { set(newValue.rawValue, forKey: "previewSize") }
    }
}

@MainActor
final class Switcher: NSObject {
    private let server = WindowServer()
    private let tap = KeyboardTap()
    private let observation = FocusObserver()
    private let previews = Previews()
    private let panel = SwitchPanel()
    private var history = History()
    private var catalog = [WindowInfo]()
    private var processes = [pid_t: NSRunningApplication]()
    private var session: SwitchSession?
    private var pendingQuits = PendingQuits()
    private var activeID: WindowKey?
    private var refreshTask: Task<Void, Never>?
    private var focusTask: Task<Void, Never>?
    private var needsRefresh = false
    private var periodic: Timer?
    private var initialCapture = true
    private var showTask: Task<Void, Never>?
    private var epoch = 0
    var enabled: Bool { tap.active }
    var captureFailed: Bool { previews.accessError }
    var previewSize: PreviewSize {
        get { panel.previewSize }
        set {
            guard newValue != panel.previewSize else { return }
            UserDefaults.standard.previewSize = newValue
            panel.previewSize = newValue
            if panel.canvas.cards.isEmpty {
                previews.refresh(catalog, previewSize: newValue)
            } else {
                showPanel()
            }
        }
    }

    private static func runningApplications() -> [pid_t: NSRunningApplication] {
        var result = [pid_t: NSRunningApplication]()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if app.processIdentifier == getpid() || app.isTerminated { continue }
            result[app.processIdentifier] = app
        }
        return result
    }

    static func applications(_ running: [pid_t: NSRunningApplication] = runningApplications()) -> [pid_t: ApplicationInfo] {
        running.mapValues { ApplicationInfo(name: $0.localizedName ?? "", hidden: $0.isHidden) }
    }

    func start() -> Bool {
        guard !enabled else { return true }
        tap.onIntent = { [weak self] in self?.handle($0) }
        tap.onRepeat = { [weak self] in self?.move($0, repeating: true) ?? false }
        panel.canvas.onPick = { [weak self] index, commit in
            guard let self, tap.switching, panel.canvas.cards.indices.contains(index) else { return }
            // A preceding Q may remove several cards. Resolve the click by window ID
            // after handling those keys so neither action can target the wrong app.
            let id = panel.canvas.cards[index].info.id
            tap.deliverPendingIntents()
            guard let picked = session?.select(id) else { return }
            if commit {
                tap.commitSelection()
            } else if panel.canvas.selected != picked {
                panel.canvas.select(picked)
            }
        }
        observation.onChange = { [weak self] in self?.refresh() }
        previews.didUpdate = { [weak self] in self?.panel.update($0, image: $1) }
        guard tap.start() else { return false }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification, NSWorkspace.didWakeNotification] {
            center.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        periodic = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        periodic?.tolerance = 1
        refresh()
        return true
    }

    @objc private func sleep() {
        tap.cancelSelection()
        previews.clear()
        initialCapture = true
    }

    func stop() {
        epoch += 1
        dismiss()
        tap.stop()
        observation.watch(nil)
        previews.clear()
        refreshTask?.cancel()
        refreshTask = nil
        needsRefresh = false
        focusTask?.cancel()
        periodic?.invalidate()
        periodic = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        catalog.removeAll()
        processes.removeAll()
        pendingQuits = PendingQuits()
        initialCapture = true
    }

    @objc private func refresh() {
        guard enabled else { return }
        guard refreshTask == nil else { needsRefresh = true; return }
        let scanStarted = ContinuousClock.now
        let running = Self.runningApplications()
        let apps = Self.applications(running)
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        observation.watch(front)
        let currentEpoch = epoch
        refreshTask = Task { [weak self, server] in
            let snapshot = await server.snapshot(apps: apps, front: front)
            guard let self, currentEpoch == epoch, !Task.isCancelled else { return }
            // Handle keys already received against the cards shown at key-down.
            // Otherwise a disappearing window could redirect Q to its neighbor.
            tap.deliverPendingIntents()
            refreshTask = nil
            let old = Set(catalog.map(\.id))
            processes = running
            let windows = pendingQuits.filter(snapshot.windows, scanStarted: scanStarted)
            activeID = snapshot.focused
            catalog = history.ordered(windows, active: activeID)
            let keys = Set(catalog.map(\.id))
            previews.trim(keys)
            if session != nil {
                updateSession()
            } else if !catalog.isEmpty && (initialCapture || !keys.isSubset(of: old)) {
                initialCapture = false
                previews.refresh(catalog.filter { !old.contains($0.id) || previews[$0.id] == nil },
                                 previewSize: previewSize)
            }
            if needsRefresh {
                needsRefresh = false
                refresh()
            }
        }
    }

    func screenAccessChanged(_ granted: Bool) {
        if granted { previews.refresh(catalog, previewSize: previewSize) } else { previews.clear() }
    }

    private func handle(_ intent: Intent) {
        switch intent {
        case .start(let reverse):
            guard enabled else { return }
            focusTask?.cancel()
            if session != nil { dismiss() }
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if let front, front != activeID?.pid, let row = catalog.first(where: { $0.id.pid == front && $0.visible }) {
                activeID = row.id
                catalog = history.ordered(catalog, active: row.id)
            }
            guard !catalog.isEmpty else { refresh(); return }
            session = SwitchSession(catalog, reverse: reverse, active: activeID)
            // A quick tap can commit directly without a one-frame flash.
            showTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled else { return }
                showTask = nil
                showPanel()
            }
        case .move(let direction):
            _ = move(direction)
        case .commit:
            let target = session?.target
            dismiss()
            if let target { activate(target) }
        case .cancel: dismiss()
        case .act(.quit):
            if let key = session?.target { quit(key) }
        case .act(let action):
            let key = session?.target
            dismiss()
            if let key { perform(action, key) }
        }
    }

    private func updateSession() {
        guard session?.update(catalog) == true, showTask == nil else { return }
        showPanel()
    }

    private func showPanel() {
        guard let session, !session.windows.isEmpty else { panel.hide(); return }
        let previousSize = panel.canvas.grid.resolvedSize
        let old = Set(panel.canvas.cards.map { $0.info.id })
        let cards = session.windows.map {
            Card(info: $0, icon: processes[$0.id.pid]?.icon, preview: previews[$0.id])
        }
        panel.show(cards, index: session.selected, newSession: old.isEmpty)
        let size = panel.canvas.grid.resolvedSize
        if previousSize != size || cards.contains(where: { !old.contains($0.info.id) }) {
            previews.refresh(session.windows, selected: session.selected, previewSize: size)
        }
    }

    /// False stops the repeat clock when the selection can no longer advance.
    private func move(_ direction: Direction, repeating: Bool = false) -> Bool {
        guard let session, !session.windows.isEmpty else { return false }
        let grid = panel.canvas.cards.isEmpty ? panel.grid(for: session.windows.map(\.size)) : panel.canvas.grid
        let next = grid.move(from: session.selected, direction, repeating: repeating)
        guard next != session.selected else { return false }
        self.session?.selected = next
        if !panel.canvas.cards.isEmpty { panel.canvas.select(next) }
        return true
    }

    private func dismiss() {
        showTask?.cancel()
        showTask = nil
        panel.hide()
        session = nil
    }

    private func activate(_ key: WindowKey) {
        guard let app = processes[key.pid], !app.isTerminated else { refresh(); return }
        history.focus(key)
        activeID = key
        catalog = history.ordered(catalog, active: key)
        focusTask?.cancel()
        focusTask = Task { [weak self, server] in
            guard !Task.isCancelled else { return }
            if app.isHidden { app.unhide() }
            _ = await server.raise(key)
            guard !Task.isCancelled, !app.isTerminated else { return }
            app.activate(options: [])
            // Activation and fullscreen Space transitions can restore the app's old key window.
            for delay in [80, 320] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, !app.isTerminated, app.isActive else { break }
                if await server.focused(key) { break }
                guard !Task.isCancelled else { break }
                _ = await server.raise(key)
            }
            self?.refresh()
        }
    }

    private func quit(_ key: WindowKey) {
        // Use the process from the scan that produced this card. Never look up
        // a replacement by PID or fall back to the frontmost application.
        let accepted = pendingQuits.request(key, in: catalog) { [processes] pid in
            guard let app = processes[pid], !app.isTerminated, app.activationPolicy == .regular else { return false }
            if let ownID = Bundle.main.bundleIdentifier, app.bundleIdentifier == ownID { return false }
            return app.terminate()
        }
        guard accepted else { NSSound.beep(); refresh(); return }
        catalog.removeAll { $0.id.pid == key.pid }
        updateSession()
        Task { [weak self, epoch] in
            try? await Task.sleep(for: PendingQuits.gracePeriod)
            guard let self, self.epoch == epoch else { return }
            refresh()
        }
    }

    private func perform(_ action: WindowAction, _ key: WindowKey) {
        Task { [weak self, server] in
            if !(await server.perform(action, on: key)) { NSSound.beep() }
            try? await Task.sleep(for: .milliseconds(180))
            self?.refresh()
        }
    }
}
