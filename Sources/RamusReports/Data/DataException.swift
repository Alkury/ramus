// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.data.DataException, MessageFormatter and
// com.ramussoft.report.xml.NoRowsException.

import Foundation

/// Java `MessageFormatter`.
public protocol MessageFormatter {
    func string(key: String, arguments: [Any?]) -> String
}

/// Java `DataException`: a report data error with a resource key and arguments
/// (localised with `ReportResources`). Java threw it as an unchecked exception from deep
/// inside the data layer; Swift propagates it with `throws`.
public struct DataException: Error, CustomStringConvertible, LocalizedError {
    public let messageKey: String?
    public let arguments: [Any?]
    /// Java `super(defaultMessage)`.
    public let defaultMessage: String?
    /// Java `DataException(Exception)`: a wrapped error.
    public let underlying: Error?

    public init(_ messageKey: String, _ defaultMessage: String? = nil, _ arguments: Any?...) {
        self.messageKey = messageKey
        self.defaultMessage = defaultMessage
        self.arguments = arguments
        self.underlying = nil
    }

    public init(wrapping error: Error) {
        messageKey = nil
        defaultMessage = nil
        arguments = []
        underlying = error
    }

    /// Java `getMessage(MessageFormatter)`.
    public func message(formatter: MessageFormatter) -> String {
        if let underlying { return underlying.localizedDescription }
        return formatter.string(key: messageKey ?? "", arguments: arguments)
    }

    /// Java `getMessage()`: localised with the report bundle.
    public var message: String {
        if let underlying { return underlying.localizedDescription }
        return ReportResources.format(messageKey ?? "", arguments)
    }

    public var description: String { message }
    public var errorDescription: String? { message }
}

/// Java `NoRowsException`: the base qualifier of an XML report has no rows.
public struct NoRowsException: Error {}

/// Generic script/report failure carrying a Java-like message.
public struct ReportError: Error, CustomStringConvertible, LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
    public var errorDescription: String? { message }
}
