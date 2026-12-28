import MPMKit
import Testing

/// Whether a display shows a full-screen Space, from the lists of Spaces that
/// the window server keeps.
struct FullScreenSpaceTests {
    private static func display(_ identifier: String, spaceType: Int) -> [String: Any] {
        ["Display Identifier": identifier, "Current Space": ["id64": 7, "type": spaceType]]
    }

    @Test func eachDisplayHasItsOwnSpace() {
        let displays = [Self.display("pear", spaceType: 0), Self.display("mango", spaceType: 4)]
        #expect(FullScreenSpace.isShown(on: "mango", in: displays))
        #expect(!FullScreenSpace.isShown(on: "pear", in: displays))
    }

    @Test func displaysThatShareTheirSpacesHaveOneList() {
        #expect(FullScreenSpace.isShown(on: "mango", in: [Self.display("Main", spaceType: 4)]))
    }

    @Test func aDisplayWithNoListShowsNoFullScreenSpace() {
        #expect(!FullScreenSpace.isShown(on: "kiwi", in: [Self.display("mango", spaceType: 4)]))
        #expect(!FullScreenSpace.isShown(on: "kiwi", in: []))
    }
}
