#if canImport(Combine)
@_exported import Combine
#else
import Foundation

/// Minimal Combine stand-ins for Linux SPM builds and unit tests.
@propertyWrapper
public struct Published<Value> {
    public var wrappedValue: Value

    public init(wrappedValue: Value) {
        self.wrappedValue = wrappedValue
    }
}

public protocol ObservableObject: AnyObject {}
#endif
