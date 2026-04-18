import Foundation

enum TimerPhase {
    case sedentary
    case breakTime
}

@MainActor
final class TimerModel {
    static let sedentaryPresets: [Int] = [1, 15, 30, 45, 60, 90]
    static let breakPresets: [Int] = [3, 5, 10]
    private static let sedentaryKey = "intervalSeconds"
    private static let breakKey = "breakSeconds"

    var sedentarySeconds: TimeInterval {
        didSet {
            UserDefaults.standard.set(sedentarySeconds, forKey: Self.sedentaryKey)
            startSedentary()
        }
    }

    var breakSeconds: TimeInterval {
        didSet {
            UserDefaults.standard.set(breakSeconds, forKey: Self.breakKey)
        }
    }

    private(set) var phase: TimerPhase = .sedentary
    private(set) var startedAt: Date = Date()
    private(set) var paused: Bool = false

    var onSedentaryElapsed: (() -> Void)?
    var onBreakElapsed: (() -> Void)?

    init() {
        let storedSed = UserDefaults.standard.double(forKey: Self.sedentaryKey)
        self.sedentarySeconds = storedSed > 0 ? storedSed : 30 * 60
        let storedBreak = UserDefaults.standard.double(forKey: Self.breakKey)
        self.breakSeconds = storedBreak > 0 ? storedBreak : 5 * 60
    }

    var currentDuration: TimeInterval {
        phase == .sedentary ? sedentarySeconds : breakSeconds
    }

    var remaining: TimeInterval {
        max(0, startedAt.addingTimeInterval(currentDuration).timeIntervalSinceNow)
    }

    func startSedentary() {
        phase = .sedentary
        paused = false
        startedAt = Date()
    }

    func startBreak() {
        phase = .breakTime
        paused = false
        startedAt = Date()
    }

    func pause() {
        paused = true
    }

    func resume() {
        paused = false
        startedAt = Date()
    }

    func togglePause() {
        if paused { resume() } else { pause() }
    }

    func tick() {
        guard !paused, remaining <= 0 else { return }
        switch phase {
        case .sedentary:
            onSedentaryElapsed?()
        case .breakTime:
            onBreakElapsed?()
        }
    }
}
