import Foundation
import Loopl
@testable import LooplUI
import XCTest

final class CardNetworkTests: XCTestCase {
    func testReviewShowsTheExactAddressAndRejectsNonWebLinks() throws {
        let address = "https://pictures.example.com/gate?pin=Blue%20tent&hour=6"
        let url = try XCTUnwrap(CardResource.webURL(address))
        XCTAssertEqual(CardResource.image(url).recipient, "pictures.example.com")
        XCTAssertEqual(CardResource.image(url).data, address)
        XCTAssertNotEqual(CardResource.image(url), .website(url))
        XCTAssertNotEqual(CardResource.image(url), .image(try XCTUnwrap(CardResource.webURL(address + "0"))))
        for invalid in ["http://example.org", "/asset", "https://", "file:///tmp/tmp.png",
                        "https://account:password@example.org", "https://alias@example.org", "calshow:123"] {
            XCTAssertNil(CardResource.webURL(invalid), invalid)
        }
    }

    func testReviewIsSpecificToEachMapIncludingTheRoute() {
        let pin = RenderComponent.Pin(lat: 40.7, lon: -74.1, label: "Coffee")
        let point = RenderComponent.Coordinate(lat: 40.71, lon: -74.12)
        let map = CardResource.map(pins: [pin], route: [point])
        XCTAssertEqual(map.recipient, "Apple Maps")
        XCTAssertEqual(map.data, "Coffee\n40.7, -74.1\n\nRoute point\n40.71, -74.12")
        XCTAssertNotEqual(map, .map(pins: [pin], route: []))
    }

    func testMarkdownDropsEmbeddedImagesAndAppLinks() {
        let md = MarkdownBody.inline("[a](calshow:2) [b](https://example.org/abc) ![picture](https://example.org/pixel.png) [c](file:///private)")
        XCTAssertTrue(md.runs.allSatisfy { $0.imageURL == nil })
        XCTAssertEqual(md.runs.compactMap { $0.link?.absoluteString }, ["https://example.org/abc"])
        for local in ["calshow:", "calshow:-120", "x-apple-reminderkit://"] {
            XCTAssertTrue(CardResource.isAgendaLink(URL(string: local)!))
        }
        for other in ["calshow://home", "calshow:1?extra=value", "x-apple-reminderkit://more", "https://example.org"] {
            XCTAssertFalse(CardResource.isAgendaLink(URL(string: other)!))
        }
    }

    func testOfflineBlocksApprovedImagesBeforeAnyRequest() async throws {
        let offline = NetworkPolicy.isOffline
        defer { NetworkPolicy.setOffline(offline) }
        NetworkPolicy.setOffline(true)
        do {
            _ = try await ApprovedImage.load(URL(string: "https://example.invalid/test.png")!)
            XCTFail("Offline mode must not fetch pictures")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .notConnectedToInternet)
        }
    }
}
