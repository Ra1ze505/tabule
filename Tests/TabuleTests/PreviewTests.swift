import Foundation
import TabuleCore
import Testing
@testable import Tabule

@Suite("Preview sizes")
@MainActor
struct PreviewTests {
    @Test func preferenceRoundTrip() throws {
        let suite = "TabuleTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(defaults.previewSize == .large)
        #expect(PreviewSize.allCases.map(\.title) == ["Small", "Medium", "Large", "Auto"])
        for (index, size) in PreviewSize.allCases.enumerated() {
            defaults.previewSize = size
            #expect(defaults.object(forKey: "previewSize") as? Int == index)
            #expect(defaults.previewSize == size)
        }
        defaults.set(100, forKey: "previewSize")
        #expect(defaults.previewSize == .large)
    }

    @Test func retinaCapturesRespectSourceResolutionAndPreviewBounds() {
        let screen = CGSize(width: 2560, height: 1440)
        let grid = Grid(sizes: [screen], screen: screen, previewSize: .large)
        let limit = CGSize(width: grid.previewLimit.width * 2, height: grid.previewLimit.height * 2)
        let pixels = Previews.captureSize(for: screen, sourceScale: 2, pixelLimit: limit)
        #expect(pixels.width > 800 && pixels.height > 420)
        #expect(pixels.width <= limit.width && pixels.height <= limit.height)
        #expect(abs(pixels.height - pixels.width * 9 / 16) <= 1)

        let small = CGSize(width: 160, height: 90)
        #expect(Previews.captureSize(for: small, sourceScale: 1, pixelLimit: limit) == small)
        #expect(Previews.captureSize(for: small, sourceScale: 2, pixelLimit: limit) == CGSize(width: 320, height: 180))
        let tall = Previews.captureSize(for: CGSize(width: 500, height: 2000), sourceScale: 1, pixelLimit: limit)
        #expect(tall.height == limit.height)
        #expect(abs(tall.width - limit.height / 4) <= 1)
    }
}
