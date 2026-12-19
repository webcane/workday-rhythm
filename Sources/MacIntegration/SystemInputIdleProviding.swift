import Foundation

@MainActor
public protocol SystemInputIdleProviding: AnyObject {
    func secondsSinceLastInput() -> TimeInterval
}
