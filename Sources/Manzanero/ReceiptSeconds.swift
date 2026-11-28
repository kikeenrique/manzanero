import Foundation

/// A time in seconds for a receipt, rounded to the millisecond and held as a
/// decimal number. A `Double` rounded to three places is a binary fraction,
/// which JSON serialization prints with all seventeen digits
/// (`1.8009999999999999`); a decimal prints as `1.801`.
enum ReceiptSeconds {
    static func milliseconds(_ value: Int64) -> NSDecimalNumber {
        NSDecimalNumber(mantissa: value.magnitude, exponent: -3, isNegative: value < 0)
    }

    static func value(_ duration: Duration) -> NSDecimalNumber {
        let components = duration.components
        return value(Double(components.seconds) + Double(components.attoseconds) / 1e18)
    }

    static func value(_ seconds: Double) -> NSDecimalNumber {
        guard seconds.isFinite, abs(seconds) < 9e15 else { return 0 }
        return milliseconds(Int64((seconds * 1000).rounded()))
    }

    /// A receipt that was parsed from JSON, written again. Parsing turns
    /// every fraction into a `Double`, so a receipt that passes through a
    /// second writer (a route annotation, a batch's steps) would print
    /// `0.3` as `0.29999999999999999` again. Each fractional number is
    /// therefore written as the shortest decimal that reads back as the
    /// same `Double`: the value is unchanged, only its digits are.
    static func data(_ receipt: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: shortestDecimals(receipt), options: [.prettyPrinted, .sortedKeys])
    }

    static func shortestDecimals(_ value: Any) -> Any {
        switch value {
        case let object as [String: Any]:
            return object.mapValues(shortestDecimals)
        case let list as [Any]:
            return list.map(shortestDecimals)
        case let number as NSNumber where !(number is NSDecimalNumber) && CFGetTypeID(number) == CFNumberGetTypeID() && CFNumberIsFloatType(number):
            let double = number.doubleValue
            guard double.isFinite, double != double.rounded() else { return value }
            // Swift prints a `Double` as the shortest decimal that reads back
            // as it. `NSDecimalNumber.doubleValue` is not exact, so it is no
            // check of that.
            let decimal = NSDecimalNumber(string: "\(double)", locale: Locale(identifier: "en_US_POSIX"))
            return decimal == .notANumber ? value : decimal
        default:
            return value
        }
    }
}
