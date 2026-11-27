import Foundation
import Testing
import EarWatchCore

/// A sensor sample whose roll about the probe axis is `degrees` (1 g ≈ 256 counts across the probe).
private func sample(roll degrees: Double, crossAxis: Double = 256) -> AccelerometerSample {
    let radians = degrees * .pi / 180
    let x = Int((crossAxis * sin(radians)).rounded())
    let y = Int((crossAxis * cos(radians)).rounded())
    func field(_ value: Int) -> UInt32 { UInt32(value < 0 ? value + 1024 : value) }
    return AccelerometerSample(raw: field(x) | field(y) << 10 | field(-20) << 20)
}

private extension LiveViewState {
    mutating func hold(roll degrees: Double, samples: Int = 60) {
        for _ in 0..<samples { apply(.accelerometer(sample(roll: degrees))) }
    }
}

@Suite struct LiveViewStateTests {
    @Test func autoRotationFollowsTheSensor() {
        var state = LiveViewState()
        state.hold(roll: 30)
        #expect(abs(state.displayAngle - 30) < 0.5)
        state.hold(roll: -45)
        #expect(abs(state.displayAngle - -45) < 0.5)
    }

    @Test func smoothingDampsAJumpAndConverges() {
        var state = LiveViewState()
        state.hold(roll: 0)

        state.apply(.accelerometer(sample(roll: 60)))
        let afterOne = state.displayAngle
        #expect(afterOne > 1 && afterOne < 30)

        state.hold(roll: 60, samples: 9)
        #expect(state.displayAngle > afterOne && state.displayAngle < 60)

        state.hold(roll: 60, samples: 40)
        #expect(abs(state.displayAngle - 60) < 0.5)
    }

    @Test func rotationTakesTheShortWayAcross180Degrees() {
        var state = LiveViewState()
        state.hold(roll: 170)
        var path: [Double] = []
        for _ in 0..<60 {
            state.apply(.accelerometer(sample(roll: -170)))
            path.append(state.displayAngle)
        }
        // Through ±180, never back through 0.
        #expect(path.allSatisfy { abs($0) >= 169.5 })
        #expect(abs(path.last! - -170) < 0.5)
    }

    @Test func setUprightWhileLockedUsesTheEarCamerasCurrentOrientation() {
        var state = LiveViewState()
        state.hold(roll: 20)
        state.apply(.toggleRotationLock)
        state.hold(roll: 80)
        state.apply(.setUpright)
        #expect(abs(state.displayAngle) < 0.5)

        state.apply(.toggleRotationLock)
        state.hold(roll: 80)
        #expect(abs(state.displayAngle) < 0.5)
        #expect(abs(state.uprightReference - 80) < 0.5)
    }

    @Test func rotationLockHoldsTheAngleUntilUnlocked() {
        var state = LiveViewState()
        state.hold(roll: 20)
        state.apply(.toggleRotationLock)
        #expect(state.isRotationLocked)

        state.hold(roll: 80)
        #expect(abs(state.displayAngle - 20) < 0.5)

        state.apply(.toggleRotationLock)
        state.hold(roll: 80)
        #expect(!state.isRotationLocked)
        #expect(abs(state.displayAngle - 80) < 0.5)
    }

    @Test func setUprightMakesTheCurrentOrientationZero() {
        var state = LiveViewState()
        state.hold(roll: 40)
        state.apply(.setUpright)
        #expect(abs(state.displayAngle) < 0.5)

        state.hold(roll: 40)
        #expect(abs(state.displayAngle) < 0.5)

        state.hold(roll: 70)
        #expect(abs(state.displayAngle - 30) < 0.5)

        // Across ±180 the reference still wraps the short way.
        state.hold(roll: -150)
        #expect(abs(state.displayAngle - 170) < 0.5)
    }

    @Test func manualRotationAddsOnTopAndResetClearsIt() {
        var state = LiveViewState()
        state.hold(roll: 10)
        state.apply(.rotateManually(by: 15))
        state.apply(.rotateManually(by: 15))
        #expect(state.manualRotation == 30)
        state.apply(.setManualRotation(200))
        #expect(state.manualRotation == -160)
        state.apply(.setManualRotation(30))
        #expect(abs(state.displayAngle - 40) < 0.5)

        state.apply(.toggleRotationLock)
        state.apply(.rotateManually(by: -50))
        #expect(abs(state.displayAngle - -10) < 0.5)

        state.apply(.resetRotation)
        #expect(state.manualRotation == 0)
        #expect(abs(state.displayAngle - 10) < 0.5)
    }

    @Test func zoomStaysBetweenOneAndFourTimes() {
        var state = LiveViewState()
        #expect(state.zoom == 1)
        state.apply(.zoomOut)
        #expect(state.zoom == 1)

        state.apply(.zoomIn)
        #expect(state.zoom > 1)
        for _ in 0..<20 { state.apply(.zoomIn) }
        #expect(state.zoom == 4)

        state.apply(.setZoom(0.3))
        #expect(state.zoom == 1)
        state.apply(.setZoom(2.5))
        #expect(state.zoom == 2.5)
        state.apply(.setZoom(9))
        #expect(state.zoom == 4)
    }

    @Test func mirrorAndAutoEnhanceToggle() {
        var state = LiveViewState()
        #expect(!state.isMirrored && !state.isAutoEnhanced)

        state.apply(.toggleMirror)
        state.apply(.toggleAutoEnhance)
        #expect(state.isMirrored && state.isAutoEnhanced)

        state.apply(.toggleAutoEnhance)
        #expect(!state.isAutoEnhanced)
    }

    @Test func persistedSubsetRoundTripsButZoomStartsAtOne() throws {
        var state = LiveViewState()
        state.hold(roll: 35)
        state.apply(.setUpright)
        state.apply(.toggleRotationLock)
        state.apply(.toggleMirror)
        state.apply(.toggleAutoEnhance)
        state.apply(.setZoom(3))
        state.apply(.rotateManually(by: 12))

        let saved = try JSONEncoder().encode(state.persisted)
        let restored = LiveViewState(restoring: try JSONDecoder().decode(LiveViewPreferences.self, from: saved))

        #expect(restored.persisted == state.persisted)
        #expect(abs(restored.uprightReference - 35) < 0.5)
        #expect(restored.isRotationLocked && restored.isMirrored && restored.isAutoEnhanced)
        #expect(restored.zoom == 1)
        #expect(restored.manualRotation == 0)
    }

    /// Preferences saved before auto enhance replaced brightness and contrast still restore.
    @Test func preferencesFromBeforeAutoEnhanceStillRestore() throws {
        let old = #"{"uprightReference":42,"isRotationLocked":false,"isMirrored":true,"brightness":0.2,"contrast":1.5}"#
        let restored = LiveViewState(restoring: try JSONDecoder().decode(LiveViewPreferences.self, from: Data(old.utf8)))

        #expect(restored.uprightReference == 42)
        #expect(restored.isMirrored)
        #expect(!restored.isAutoEnhanced)
    }

    @Test func samplesWithTheProbePointingStraightUpOrDownAreIgnored() {
        var state = LiveViewState()
        state.hold(roll: 25)
        for _ in 0..<30 { state.apply(.accelerometer(sample(roll: -120, crossAxis: 30))) }
        #expect(abs(state.displayAngle - 25) < 0.5)
    }
}
