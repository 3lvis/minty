import XCTest

final class GreeterTests: XCTestCase {
    func test_greet() {
        let greeter = Greeter()
        XCTAssertEqual(greeter.greet(name: "Minty"), "Hello, Minty!")
    }

    func test_failure_example() {
        let greeter = Greeter()
        // Intentional mismatch to simulate a failing assertion in logs.
        XCTAssertEqual(greeter.greet(name: "World"), "Hi, World!")
    }
}
