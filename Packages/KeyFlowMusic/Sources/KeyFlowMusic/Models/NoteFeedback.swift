import Foundation

public enum NoteFeedback: String, Sendable {
    case pending
    case correct
    case early
    case late
    case wrong
    case missed
}
