import Foundation
import Testing
@testable import LoopbackMic

@Suite struct ConfigTests {
    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    @Test func defaults() {
        let c = Config()
        #expect(c.deviceName == "LoopbackMic")
        #expect(c.mode == .all)
        #expect(c.exclude == ["us.zoom.xos"])
        #expect(c.include.isEmpty)
        #expect(c.startOnLaunch)
    }

    @Test func emptyObjectDecodesToDefaults() throws {
        #expect(try decode("{}") == Config())
    }

    @Test func partialKeysKeepOtherDefaults() throws {
        let c = try decode(#"{"deviceName": "Studio", "startOnLaunch": false}"#)
        #expect(c.deviceName == "Studio")
        #expect(!c.startOnLaunch)
        #expect(c.mode == .all)
        #expect(c.exclude == ["us.zoom.xos"])
    }

    @Test func emptyExcludeIsNotReplacedByDefault() throws {
        #expect(try decode(#"{"exclude": []}"#).exclude.isEmpty)
    }

    @Test func unknownModeFails() {
        #expect(throws: DecodingError.self) { try decode(#"{"mode": "some"}"#) }
    }

    @Test func wrongTypeFails() {
        #expect(throws: DecodingError.self) { try decode(#"{"exclude": "us.zoom.xos"}"#) }
    }

    @Test func unknownKeysAreIgnored() throws {
        #expect(try decode(#"{"futureKey": 1}"#) == Config())
    }

    @Test func roundTrip() throws {
        var c = Config()
        c.deviceName = "X"
        c.mode = .only
        c.include = ["com.example.a", "com.example.b"]
        c.exclude = []
        c.startOnLaunch = false
        let data = try JSONEncoder().encode(c)
        #expect(try JSONDecoder().decode(Config.self, from: data) == c)
    }

    @Test func appsFollowsMode() {
        var c = Config()
        c.exclude = ["ex"]
        c.include = ["in"]
        #expect(c.apps == ["ex"])
        c.mode = .only
        #expect(c.apps == ["in"])
    }
}
