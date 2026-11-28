import Foundation
import Testing
@testable import Manzanero

struct ReceiptSecondsTests {
    /// A receipt's seconds print as the decimal they are, not as the nearest
    /// binary fraction's seventeen digits (`1.8009999999999999`).
    @Test func secondsPrintAsADecimalOfMilliseconds() throws {
        func printed(_ value: NSDecimalNumber) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: ["s": value]), as: UTF8.self)
        }
        #expect(try printed(ReceiptSeconds.value(.milliseconds(1801))) == #"{"s":1.801}"#)
        #expect(try printed(ReceiptSeconds.value(.microseconds(4_089_400))) == #"{"s":4.089}"#)
        #expect(try printed(ReceiptSeconds.value(2.3210000000000002)) == #"{"s":2.321}"#)
        #expect(try printed(ReceiptSeconds.milliseconds(300)) == #"{"s":0.3}"#)
        #expect(try printed(ReceiptSeconds.milliseconds(10_000)) == #"{"s":10}"#)
        #expect(try printed(ReceiptSeconds.value(.zero)) == #"{"s":0}"#)
        // A receipt parsed and written again keeps its digits, and a number
        // that needs seventeen digits keeps its value.
        let parsed = try JSONSerialization.jsonObject(with: Data(#"{"a":[0.3,1.801,2,true,15.999999999999996],"b":{"c":1e-7,"d":"0.3"}}"#.utf8))
        let again = String(decoding: try JSONSerialization.data(withJSONObject: ReceiptSeconds.shortestDecimals(parsed), options: [.sortedKeys]), as: UTF8.self)
        #expect(again == #"{"a":[0.3,1.801,2,true,15.999999999999996],"b":{"c":0.0000001,"d":"0.3"}}"#)
        // Read back, it is the same number a caller compared before.
        #expect(ReceiptSeconds.value(.seconds(2)) as? Double == 2 && ReceiptSeconds.value(Double.nan) == 0)
    }
}
