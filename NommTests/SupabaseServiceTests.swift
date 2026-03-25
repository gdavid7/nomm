import XCTest
@testable import Nomm

final class SupabaseServiceTests: XCTestCase {

    func testSharedInstanceExists() {
        // SupabaseService should always return a non-nil shared instance
        let service = SupabaseService.shared
        XCTAssertNotNil(service)
    }

    func testIsConfiguredProperty() {
        // In test environment, config.xcconfig may or may not exist
        // The important thing is that it doesn't crash
        let service = SupabaseService.shared
        // isConfigured should be a Bool (no crash)
        _ = service.isConfigured
    }

    func testClientExists() {
        // Even without credentials, a dummy client should exist (no crash)
        let service = SupabaseService.shared
        XCTAssertNotNil(service.client)
    }
}
