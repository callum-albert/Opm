import Testing
@testable import OMPDesktop
struct UpdateTests {
    @Test func comparesNumericReleaseVersions() throws {
        #expect(try #require(ReleaseVersion("v0.10.0")) > #require(ReleaseVersion("0.9.9")))
        #expect(ReleaseVersion("v1.0.0") == ReleaseVersion("1.0.0"))
        #expect(ReleaseVersion("1.0.0-beta.1") == nil)
        #expect(ReleaseVersion("invalid") == nil)
    }
}
