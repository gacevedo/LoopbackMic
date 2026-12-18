import Testing
@testable import LoopbackMic

@Suite struct TapDeviceTests {
    @Test func appsWithoutHelpersPassThrough() {
        #expect(TapDevice.expandedBundleIDs(["us.zoom.xos"]) == ["us.zoom.xos"])
        #expect(TapDevice.expandedBundleIDs([]) == [])
    }

    @Test func helpersFollowTheirApp() {
        #expect(TapDevice.expandedBundleIDs(["com.apple.Safari", "us.zoom.xos"])
                == ["com.apple.Safari", "com.apple.WebKit.GPU", "us.zoom.xos"])
        #expect(TapDevice.expandedBundleIDs(["com.google.Chrome"])
                == ["com.google.Chrome", "com.google.Chrome.helper"])
    }

    @Test func duplicatesAreRemoved() {
        #expect(TapDevice.expandedBundleIDs(["com.apple.Safari", "com.apple.WebKit.GPU", "com.apple.Safari"])
                == ["com.apple.Safari", "com.apple.WebKit.GPU"])
    }

    @Test func errorDescription() {
        #expect(CoreAudioError(what: "AudioDeviceStart", status: -50).description
                == "AudioDeviceStart failed (OSStatus -50)")
    }
}
