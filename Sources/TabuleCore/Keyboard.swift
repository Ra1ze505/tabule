public enum Direction: Equatable, Sendable { case next, previous, up, down }
public enum WindowAction: Equatable, Sendable { case close, minimize, quit }
public enum Intent: Equatable, Sendable {
    case start(reverse: Bool), move(Direction), commit, cancel, act(WindowAction)
}

public struct KeyInput: Sendable {
    public enum Phase: Sendable { case down, up, flags }
    public let code: UInt16
    public let phase: Phase
    public let command: Bool
    public let shift: Bool
    public let otherModifier: Bool
    public let repeated: Bool

    public init(_ code: UInt16, _ phase: Phase, command: Bool = true, shift: Bool = false,
                otherModifier: Bool = false, repeated: Bool = false) {
        self.code = code
        self.phase = phase
        self.command = command
        self.shift = shift
        self.otherModifier = otherModifier
        self.repeated = repeated
    }
}

public struct KeyResult: Equatable {
    public var consume: Bool
    public var intents: [Intent]
    public init(_ consume: Bool, _ intents: [Intent] = []) {
        self.consume = consume
        self.intents = intents
    }
}

public struct Keyboard {
    public private(set) var switching = false
    /// Only the app's repeat clock drives held Tab and Shift. macOS does not
    /// generate repeating keyDown events for a standalone modifier.
    public private(set) var repeatDirection: Direction?
    // A standalone Shift press moves immediately. The first Tab in the same
    // chord completes that step; later Tabs continue moving backwards.
    private enum ShiftState { case up, stepped, held }
    private var shiftState: ShiftState = .up
    private var swallowed = Set<UInt16>()

    public init() {}

    public mutating func finish() {
        switching = false
        repeatDirection = nil
        shiftState = .up
    }

    /// Once the hold delay has passed, a new Tab is a separate press even
    /// if Shift is still held at the first card.
    public mutating func beginRepeating() {
        if shiftState == .stepped { shiftState = .held }
    }

    /// Physical key positions keep Vim shortcuts usable with a Cyrillic input source.
    public mutating func handle(_ key: KeyInput) -> KeyResult {
        if key.phase == .up {
            if key.code == 48 && repeatDirection == .next { repeatDirection = nil }
            return KeyResult(swallowed.remove(key.code) != nil)
        }
        if key.phase == .flags {
            guard switching else { return KeyResult(false) }
            if !key.command {
                finish()
                return KeyResult(false, [.commit])
            }
            if key.code == 56 || key.code == 60 {
                if !key.shift {
                    shiftState = .up
                    if repeatDirection == .previous {
                        repeatDirection = swallowed.contains(48) ? .next : nil
                    }
                } else if shiftState == .up {
                    shiftState = .stepped
                    repeatDirection = .previous
                    return KeyResult(false, [.move(.previous)])
                }
            }
            return KeyResult(false)
        }

        // A held Q must never quit the card that replaces the original target.
        if switching && key.code == 12 && swallowed.contains(key.code) {
            return KeyResult(true)
        }
        if key.repeated && key.code == 48 {
            return KeyResult(switching || swallowed.contains(key.code))
        }
        if key.repeated && swallowed.contains(key.code) && (!switching || [12, 13, 46].contains(key.code)) {
            return KeyResult(true)
        }
        if !key.repeated { swallowed.remove(key.code) }
        if !switching {
            guard key.code == 48, key.command, !key.otherModifier, !key.repeated else {
                return KeyResult(false)
            }
            switching = true
            shiftState = key.shift ? .held : .up
            repeatDirection = key.shift ? .previous : .next
            swallowed.insert(key.code)
            return KeyResult(true, [.start(reverse: key.shift)])
        }

        guard key.command else {
            finish()
            return KeyResult(false, [.cancel])
        }
        let alreadyStepped = shiftState == .stepped
        shiftState = key.shift ? .held : .up
        repeatDirection = key.code == 48 ? (key.shift ? .previous : .next) : nil
        if key.code == 48 && key.shift && alreadyStepped {
            swallowed.insert(key.code)
            return KeyResult(true)
        }
        let intent: Intent
        switch key.code {
        case 53: intent = .cancel
        case 36, 76: intent = .commit
        case 48: intent = .move(key.shift ? .previous : .next)
        case 4, 123: intent = .move(.previous) // H
        case 37, 124: intent = .move(.next)   // L
        case 38, 125: intent = .move(.down)   // J
        case 40, 126: intent = .move(.up)     // K
        case 13 where !key.otherModifier && !key.shift: intent = .act(.close)
        case 46 where !key.otherModifier && !key.shift: intent = .act(.minimize)
        case 12 where !key.otherModifier && !key.shift: intent = .act(.quit)
        default:
            finish()
            return KeyResult(false, [.cancel])
        }
        if case .act(let action) = intent {
            if key.repeated { return KeyResult(true) }
            if action != .quit { finish() }
        }
        if intent == .cancel || intent == .commit { finish() }
        swallowed.insert(key.code)
        return KeyResult(true, [intent])
    }
}
