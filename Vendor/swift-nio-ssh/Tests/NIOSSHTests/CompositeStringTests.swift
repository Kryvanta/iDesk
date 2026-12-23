import NIOCore
import XCTest

@testable import NIOSSH

final class CompositeStringTests: XCTestCase {
    /// The length prefix must fit even when the buffer is exactly full (it used to trap, which crashed the app).
    func testCompositeStringGrowsAFullBuffer() {
        var buffer = ByteBufferAllocator().buffer(capacity: 16)
        buffer.writeRepeatingByte(0, count: buffer.writableBytes)
        XCTAssertEqual(buffer.writeCompositeSSHString { $0.writeInteger(UInt8(7)) }, 5)
        XCTAssertEqual(Array(buffer.readableBytesView.suffix(5)), [0, 0, 0, 1, 7])
    }
}
