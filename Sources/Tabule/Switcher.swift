import AppKit
import TabuleCore

@MainActor
final class Switcher: NSObject {
    private let server = WindowServer()
    private let tap = KeyboardTap()
    private let observation = FocusObserver()
    private let previews = Previews()
    private let panel = SwitchPanel()
    private var history = History()
    private var catalog = [WindowInfo]()
    private var session = [WindowInfo]()
    private var activeID: WindowKey?
    private var selected = 0
    private var refreshTask: Task<Void, Never>?
    private var focusTask: Task<Void, Never>?
    private var needsRefresh = false
    private var periodic: Timer?
    private var initialCapture = true
    private var showTask: Task<Void, Never>?
    private var epoch = 0
    var enabled: Bool { tap.active }
    var captureFailed: Bool { previews.accessError }

    static func applications() -> [pid_t: ApplicationInfo] {
        var result = [pid_t: ApplicationInfo]()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if app.processIdentifier == getpid() || app.isTerminated { continue }
            result[app.processIdentifier] = ApplicationInfo(name: app.localizedName ?? "", hidden: app.isHidden)
        }
        return result
    }

    func start() -> Bool {
        guard !enabled else { return true }
        tap.onIntent = { [weak self] in self?.handle($0) }
        tap.onRepeat = { [weak self] in self?.move($0, repeating: true) ?? false }
        panel.canvas.onPick = { [weak self] index, commit in
            // A keyboard commit or cancellation can still be queued on the main thread.
            guard let self, tap.switching, session.indices.contains(index) else { return }
            selected = index
            if commit { tap.commitSelection() }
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
        initialCapture = true
    }

    @objc private func refresh() {
        guard enabled else { return }
        guard refreshTask == nil else { needsRefresh = true; return }
        let apps = Self.applications()
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        observation.watch(front)
        let currentEpoch = epoch
        refreshTask = Task { [weak self, server] in
            let snapshot = await server.snapshot(apps: apps, front: front)
            guard let self, currentEpoch == epoch, !Task.isCancelled else { return }
            refreshTask = nil
            let old = Set(catalog.map(\.id))
            activeID = snapshot.focused
            catalog = history.ordered(snapshot.windows, active: snapshot.focused)
            let keys = Set(catalog.map(\.id))
            previews.trim(keys)
            if session.isEmpty && !catalog.isEmpty && (initialCapture || !keys.isSubset(of: old)) {
                initialCapture = false
                previews.refresh(catalog.filter { !old.contains($0.id) || previews[$0.id] == nil })
            }
            if needsRefresh {
                needsRefresh = false
                refresh()
            }
        }
    }

    func screenAccessChanged(_ granted: Bool) {
        if granted { previews.refresh(catalog) } else { previews.clear() }
    }

    private func handle(_ intent: Intent) {
        switch intent {
        case .start(let reverse):
            guard enabled else { return }
            focusTask?.cancel()
            if !session.isEmpty { dismiss() }
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if let front, front != activeID?.pid, let row = catalog.first(where: { $0.id.pid == front && $0.visible }) {
                activeID = row.id
                catalog = history.ordered(catalog, active: row.id)
            }
            session = catalog
            guard !session.isEmpty else { refresh(); return }
            selected = reverse ? session.count - 1 : (session.first?.id == activeID ? 1 % session.count : 0)
            // A quick tap can commit directly without a one-frame flash.
            showTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled, !session.isEmpty else { return }
                let cards = session.map {
                    Card(info: $0, icon: NSRunningApplication(processIdentifier: $0.id.pid)?.icon,
                         preview: previews[$0.id])
                }
                panel.show(cards, index: selected, newSession: true)
                previews.refresh(session, selected: selected)
            }
        case .move(let direction):
            _ = move(direction)
        case .commit:
            guard session.indices.contains(selected) else { return }
            let target = session[selected].id
            dismiss()
            activate(target)
        case .cancel: dismiss()
        case .act(let action):
            guard session.indices.contains(selected) else { return }
            let key = session[selected].id
            dismiss()
            perform(action, key)
        }
    }

    /// False stops the repeat clock when the selection can no longer advance.
    private func move(_ direction: Direction, repeating: Bool = false) -> Bool {
        guard !session.isEmpty else { return false }
        let grid = panel.canvas.cards.isEmpty ?
            Grid(sizes: session.map(\.size), screen: NSScreen.main?.frame.size ?? CGSize(width: 1440, height: 900)) :
            panel.canvas.grid
        let next = grid.move(from: selected, direction, repeating: repeating)
        guard next != selected else { return false }
        selected = next
        if !panel.canvas.cards.isEmpty { panel.canvas.select(selected) }
        return true
    }

    private func dismiss() {
        showTask?.cancel()
        showTask = nil
        panel.hide()
        session.removeAll()
    }

    private func activate(_ key: WindowKey) {
        guard let app = NSRunningApplication(processIdentifier: key.pid), !app.isTerminated else { refresh(); return }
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

    private func perform(_ action: WindowAction, _ key: WindowKey) {
        Task { [weak self, server] in
            let success: Bool
            if action == .quit {
                success = NSRunningApplication(processIdentifier: key.pid)?.terminate() ?? false
            } else {
                success = await server.perform(action, on: key)
            }
            if !success { NSSound.beep() }
            try? await Task.sleep(for: .milliseconds(180))
            self?.refresh()
        }
    }
}
