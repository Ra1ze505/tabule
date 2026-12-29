import AppKit
@preconcurrency import ScreenCaptureKit
import TabuleCore

@MainActor
final class Previews {
    private var cache = [WindowKey: NSImage]()
    private var recent = [WindowKey]()
    private var task: Task<Void, Never>?
    private var generation = 0
    var didUpdate: ((WindowKey, NSImage) -> Void)?
    private(set) var accessError = false

    subscript(key: WindowKey) -> NSImage? { cache[key] }

    func trim(_ keys: Set<WindowKey>) {
        recent.removeAll { !keys.contains($0) }
        cache = cache.filter { keys.contains($0.key) }
    }

    func clear() {
        generation += 1
        task?.cancel()
        task = nil
        recent.removeAll()
        cache.removeAll()
    }

    func refresh(_ windows: [WindowInfo], selected: Int = 0) {
        guard !windows.isEmpty else { return }
        #if DEBUG
        let ownWindows = windows.allSatisfy { $0.id.pid == getpid() }
        #else
        let ownWindows = false
        #endif
        guard ownWindows || CGPreflightScreenCaptureAccess() else { return }
        generation += 1
        let request = generation
        task?.cancel()
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let content: SCShareableContent
                if ownWindows, #available(macOS 14.4, *) {
                    content = try await SCShareableContent.currentProcess
                } else {
                    content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                }
                guard request == generation, !Task.isCancelled else { return }
                accessError = false
                var sources = [WindowKey: SCWindow]()
                for source in content.windows {
                    guard let pid = source.owningApplication?.processID else { continue }
                    sources[WindowKey(pid, source.windowID)] = source
                }
                let priority = windows.indices.sorted { abs($0 - selected) < abs($1 - selected) }
                for i in priority {
                    guard request == generation, !Task.isCancelled else { return }
                    let info = windows[i]
                    if (info.minimized || info.hidden) && cache[info.id] != nil { continue }
                    guard let source = sources[info.id], source.frame.width > 0, source.frame.height > 0 else { continue }
                    let filter = SCContentFilter(desktopIndependentWindow: source)
                    let config = SCStreamConfiguration()
                    config.showsCursor = false
                    config.ignoreShadowsSingleWindow = true
                    let scale = min(800 / source.frame.width, 420 / source.frame.height, 2)
                    config.width = max(2, Int(source.frame.width * scale))
                    config.height = max(2, Int(source.frame.height * scale))
                    guard let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
                          cg.width > 1, cg.height > 1 else { continue }
                    guard request == generation, !Task.isCancelled else { return }
                    let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                    cache[info.id] = image
                    recent.removeAll { $0 == info.id }
                    recent.append(info.id)
                    if recent.count > 64 { cache[recent.removeFirst()] = nil }
                    didUpdate?(info.id, image)
                }
            } catch {
                if request == generation { accessError = true }
            }
        }
    }
}
