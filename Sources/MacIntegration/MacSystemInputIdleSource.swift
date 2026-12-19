import CoreGraphics
import Foundation

/// Давность последнего ввода с клавиатуры, мыши или планшета.
@MainActor
public final class MacSystemInputIdleSource: SystemInputIdleProviding {
    public init() {}

    public func secondsSinceLastInput() -> TimeInterval {
        let anyInput = CGEventType(rawValue: ~0) ?? .null
        let seconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        return max(0, seconds)
    }
}
