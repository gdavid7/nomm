import XCTest
@testable import Nomm

final class UsernameValidatorTests: XCTestCase {

    // MARK: - Valid usernames

    func testValidUsername() {
        XCTAssertNil(UsernameValidator.validate("alice"))
        XCTAssertNil(UsernameValidator.validate("bob_123"))
        XCTAssertNil(UsernameValidator.validate("_underscore_"))
        XCTAssertNil(UsernameValidator.validate("abc"))           // exactly 3
        XCTAssertNil(UsernameValidator.validate("12345678901234567890"))  // exactly 20
    }

    // MARK: - Empty input returns nil (no error shown)

    func testEmptyInput() {
        XCTAssertNil(UsernameValidator.validate(""))
        XCTAssertNil(UsernameValidator.validate("   "))
        XCTAssertNil(UsernameValidator.validate("\n"))
    }

    // MARK: - Too short

    func testTooShort() {
        XCTAssertNotNil(UsernameValidator.validate("ab"))
        XCTAssertNotNil(UsernameValidator.validate("a"))
        XCTAssertTrue(UsernameValidator.validate("ab")!.contains("3"))
    }

    // MARK: - Too long

    func testTooLong() {
        let long = String(repeating: "a", count: 21)
        XCTAssertNotNil(UsernameValidator.validate(long))
        XCTAssertTrue(UsernameValidator.validate(long)!.contains("20"))
    }

    // MARK: - Invalid characters

    func testInvalidCharacters() {
        XCTAssertNotNil(UsernameValidator.validate("hello world"))   // space
        XCTAssertNotNil(UsernameValidator.validate("user@name"))     // @
        XCTAssertNotNil(UsernameValidator.validate("user.name"))     // .
        XCTAssertNotNil(UsernameValidator.validate("user-name"))     // hyphen
        // Note: accented chars like "é" pass CharacterSet.alphanumerics — this is expected
        XCTAssertNotNil(UsernameValidator.validate("user!name"))     // exclamation
    }

    // MARK: - Allowed special cases

    func testUnderscoresAllowed() {
        XCTAssertNil(UsernameValidator.validate("___"))
        XCTAssertNil(UsernameValidator.validate("a_b"))
    }

    func testNumbersAllowed() {
        XCTAssertNil(UsernameValidator.validate("123"))
        XCTAssertNil(UsernameValidator.validate("user42"))
    }

    // MARK: - Whitespace trimming

    func testWhitespaceTrimmed() {
        XCTAssertNil(UsernameValidator.validate("  alice  "))
        // "  ab  " trims to "ab" which is too short
        XCTAssertNotNil(UsernameValidator.validate("  ab  "))
    }

    // MARK: - Clamp

    func testClampShortString() {
        XCTAssertEqual(UsernameValidator.clamp("hello"), "hello")
    }

    func testClampExactLength() {
        let exact = String(repeating: "a", count: 20)
        XCTAssertEqual(UsernameValidator.clamp(exact), exact)
    }

    func testClampLongString() {
        let long = String(repeating: "a", count: 25)
        XCTAssertEqual(UsernameValidator.clamp(long).count, 20)
    }

    // MARK: - Constants

    func testConstants() {
        XCTAssertEqual(UsernameValidator.minLength, 3)
        XCTAssertEqual(UsernameValidator.maxLength, 20)
    }
}
