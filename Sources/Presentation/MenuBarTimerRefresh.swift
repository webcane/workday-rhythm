import Foundation
import SessionCoordinator

@MainActor
final class MenuBarTimerRefresh {
    typealias Action = @MainActor () -> Void

    private let tick: Action
    private let schedule: (@escaping Action) -> Action
    private var cancel: Action?
    private var generation = 0

    init(tick: @escaping Action, schedule: @escaping (@escaping Action) -> Action) {
        self.tick = tick
        self.schedule = schedule
    }

    convenience init(tick: @escaping Action) {
        self.init(tick: tick) { action in
            let timer = Timer(timeInterval: 1, repeats: true) { _ in
                // Таймер выполняется в главном run loop.
                MainActor.assumeIsolated { action() }
            }
            RunLoop.main.add(timer, forMode: .common)
            return { timer.invalidate() }
        }
    }

    func update(for stage: SessionStage) {
        guard stage == .focus || stage == .rest else {
            stop()
            return
        }
        guard cancel == nil else { return }
        generation += 1
        let scheduledGeneration = generation
        cancel = schedule { [weak self] in
            guard let self, self.generation == scheduledGeneration else { return }
            self.tick()
        }
    }

    func stop() {
        guard let cancel else { return }
        generation += 1
        self.cancel = nil
        cancel()
    }
}
