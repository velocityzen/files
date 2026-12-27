import Bytes
import Testing

@testable import BytesReader

@Suite("Media tags error")
struct MediaTagsErrorTests {
    @Test("The error of a read keeps its meaning and its reason")
    func readErrors() {
        #expect(
            MediaTagsError(.unreadable("permission denied", code: .EACCES))
                == .unreadable("permission denied"))
        #expect(MediaTagsError(ByteReaderError.damaged) == .damaged)
        #expect(MediaTagsError(ByteReaderError.readLimitExceeded) == .readLimitExceeded)
    }
}
