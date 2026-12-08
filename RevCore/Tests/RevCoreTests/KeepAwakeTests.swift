import Foundation
import Testing
@testable import RevCore

private final class MockAssertionDriver: KeepAwakeAssertionDriver {
    struct Acquisition: Equatable {
        let handle: KeepAwakeAssertionHandle
        let mode: KeepAwakeAssertionMode
        let reason: String
    }

    private var nextID: UInt32 = 1
    var shouldFailAcquire = false
    private(set) var acquisitions: [Acquisition] = []
    private(set) var releasedHandles: [KeepAwakeAssertionHandle] = []
    private(set) var activeHandles: Set<KeepAwakeAssertionHandle> = []

    func acquire(mode: KeepAwakeAssertionMode, reason: String) -> KeepAwakeAssertionHandle? {
        if shouldFailAcquire { return nil }
        let handle = KeepAwakeAssertionHandle(rawValue: nextID)
        nextID += 1
        acquisitions.append(Acquisition(handle: handle, mode: mode, reason: reason))
        activeHandles.insert(handle)
        return handle
    }

    func release(_ handle: KeepAwakeAssertionHandle) {
        releasedHandles.append(handle)
        activeHandles.remove(handle)
    }
}

@Suite struct KeepAwakeTests {
    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private static func utcDate(
        year: Int = 2026,
        month: Int = 6,
        day: Int = 15,
        hour: Int,
        minute: Int,
        second: Int = 0
    ) -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: TimeZone(secondsFromGMT: 0),
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )
        return utcCalendar.date(from: components)!
    }

    @Test func durationPresetsHaveExpectedDurationsAndLabels() {
        let expected: [(KeepAwakeDurationPreset, TimeInterval, String)] = [
            (.fifteenMinutes, 900, "15 min"),
            (.thirtyMinutes, 1_800, "30 min"),
            (.oneHour, 3_600, "1 hour"),
            (.twoHours, 7_200, "2 hours"),
            (.fiveHours, 18_000, "5 hours"),
        ]
        XCTAssertEqual(KeepAwakeDurationPreset.allCases.count, expected.count)
        for (preset, duration, label) in expected {
            XCTAssertEqual(preset.duration, duration)
            XCTAssertEqual(preset.label, label)
        }
    }

    @Test func startIndefiniteAndTurnOffAcquireAndReleaseAssertion() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let now = Self.utcDate(hour: 10, minute: 0)

        XCTAssertFalse(engine.isActive)
        XCTAssertTrue(engine.start(.indefinite, now: now))
        XCTAssertTrue(engine.isActive)
        XCTAssertEqual(engine.activeSession?.kind, .indefinite)
        XCTAssertEqual(engine.activeSession?.expiresAt, nil)
        XCTAssertEqual(engine.activeSession?.assertionMode, .preventDisplaySleep)
        XCTAssertEqual(engine.lastSavedSession, .indefinite)
        XCTAssertEqual(driver.activeHandles.count, 1)
        XCTAssertEqual(driver.acquisitions.last?.mode, .preventDisplaySleep)

        engine.turnOff()
        XCTAssertFalse(engine.isActive)
        XCTAssertEqual(engine.lastEndReason, .userDisabled)
        XCTAssertTrue(driver.activeHandles.isEmpty)
        XCTAssertEqual(driver.releasedHandles.count, 1)

        // Repeated turnOff is a no-op and does not double-release.
        engine.turnOff()
        XCTAssertEqual(driver.releasedHandles.count, 1)
    }

    @Test func presetDurationExpiresAndReleasesAssertion() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let start = Self.utcDate(hour: 10, minute: 0)

        XCTAssertTrue(engine.start(.preset(.fifteenMinutes), now: start))
        XCTAssertEqual(engine.activeSession?.expiresAt, start.addingTimeInterval(900))
        XCTAssertEqual(engine.lastSavedSession, .preset(.fifteenMinutes))
        XCTAssertEqual(driver.activeHandles.count, 1)

        // Not expired one second before deadline.
        XCTAssertFalse(engine.tick(now: start.addingTimeInterval(899)))
        XCTAssertTrue(engine.isActive)
        XCTAssertEqual(driver.activeHandles.count, 1)

        // Expires at exact deadline and releases assertion.
        XCTAssertTrue(engine.tick(now: start.addingTimeInterval(900)))
        XCTAssertFalse(engine.isActive)
        XCTAssertEqual(engine.lastEndReason, .expired)
        XCTAssertTrue(driver.activeHandles.isEmpty)
        XCTAssertEqual(driver.releasedHandles.count, 1)

        // Further ticks do not release again.
        XCTAssertFalse(engine.tick(now: start.addingTimeInterval(1_000)))
        XCTAssertEqual(driver.releasedHandles.count, 1)
    }

    @Test func switchingSessionsReplacesAssertionWithoutLeaking() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let start = Self.utcDate(hour: 10, minute: 0)

        XCTAssertTrue(engine.start(.preset(.thirtyMinutes), now: start))
        let firstHandle = engine.activeHandle
        XCTAssertTrue(firstHandle != nil)

        let later = start.addingTimeInterval(120)
        XCTAssertTrue(engine.start(.preset(.twoHours), now: later))
        let secondHandle = engine.activeHandle

        XCTAssertTrue(secondHandle != nil)
        XCTAssertTrue(firstHandle != secondHandle)
        XCTAssertEqual(engine.activeSession?.kind, .preset(.twoHours))
        XCTAssertEqual(engine.activeSession?.expiresAt, later.addingTimeInterval(7_200))
        XCTAssertEqual(driver.activeHandles, [secondHandle!])
        XCTAssertEqual(driver.releasedHandles, [firstHandle!])
    }

    @Test func toggleIndefinitelyStartsWhenOffAndStopsAnyActiveSession() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let now = Self.utcDate(hour: 11, minute: 0)

        XCTAssertTrue(engine.toggleIndefinitely(now: now))
        XCTAssertEqual(engine.activeSession?.kind, .indefinite)
        XCTAssertEqual(driver.activeHandles.count, 1)

        XCTAssertFalse(engine.toggleIndefinitely(now: now.addingTimeInterval(10)))
        XCTAssertFalse(engine.isActive)
        XCTAssertTrue(driver.activeHandles.isEmpty)

        // Also turns off an active timed session rather than switching to indefinite.
        XCTAssertTrue(engine.start(.preset(.oneHour), now: now.addingTimeInterval(20)))
        XCTAssertFalse(engine.toggleIndefinitely(now: now.addingTimeInterval(30)))
        XCTAssertFalse(engine.isActive)
        XCTAssertTrue(driver.activeHandles.isEmpty)
    }

    @Test func untilTimeResolvesTodayTomorrowExactMinuteAndMidnight() {
        let calendar = Self.utcCalendar

        // Later today: 14:15 -> 17:30 same day.
        let afternoon = Self.utcDate(day: 15, hour: 14, minute: 15)
        let laterToday = KeepAwakeClockTime(hour: 17, minute: 30)
            .nextDate(after: afternoon, calendar: calendar)
        XCTAssertEqual(laterToday, Self.utcDate(day: 15, hour: 17, minute: 30))

        // Earlier time today rolls over to tomorrow: 14:15 -> 09:00 next day.
        let tomorrowMorning = KeepAwakeClockTime(hour: 9, minute: 0)
            .nextDate(after: afternoon, calendar: calendar)
        XCTAssertEqual(tomorrowMorning, Self.utcDate(day: 16, hour: 9, minute: 0))

        // Exact current minute rolls over to tomorrow.
        let exactSameTime = KeepAwakeClockTime(hour: 14, minute: 15)
            .nextDate(after: afternoon, calendar: calendar)
        XCTAssertEqual(exactSameTime, Self.utcDate(day: 16, hour: 14, minute: 15))

        // Midnight from 23:30 resolves to 00:00 next day.
        let lateNight = Self.utcDate(day: 15, hour: 23, minute: 30)
        let midnight = KeepAwakeClockTime(hour: 0, minute: 0)
            .nextDate(after: lateNight, calendar: calendar)
        XCTAssertEqual(midnight, Self.utcDate(day: 16, hour: 0, minute: 0))
    }

    @Test func untilSessionStartsAndExpiresAtTargetTime() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let now = Self.utcDate(day: 15, hour: 14, minute: 15)
        let clock = KeepAwakeClockTime(hour: 15, minute: 0)

        XCTAssertTrue(engine.start(.until(clock), now: now))
        let expectedExpiry = Self.utcDate(day: 15, hour: 15, minute: 0)
        XCTAssertEqual(engine.activeSession?.kind, .until(clock))
        XCTAssertEqual(engine.activeSession?.expiresAt, expectedExpiry)
        XCTAssertEqual(
            engine.lastSavedSession,
            .until(clockTime: clock, targetDate: expectedExpiry)
        )

        XCTAssertFalse(engine.tick(now: Self.utcDate(day: 15, hour: 14, minute: 59, second: 59)))
        XCTAssertTrue(engine.isActive)

        XCTAssertTrue(engine.tick(now: expectedExpiry))
        XCTAssertFalse(engine.isActive)
        XCTAssertEqual(engine.lastEndReason, .expired)
        XCTAssertTrue(driver.activeHandles.isEmpty)
    }

    @Test func allowDisplaySleepSwapsAssertionAndPreservesExpiry() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let start = Self.utcDate(hour: 10, minute: 0)

        // Default keeps display awake.
        XCTAssertFalse(engine.allowDisplaySleep)
        XCTAssertTrue(engine.start(.preset(.oneHour), now: start))
        let originalExpiry = engine.activeSession?.expiresAt
        let firstHandle = engine.activeHandle
        XCTAssertEqual(driver.acquisitions.last?.mode, .preventDisplaySleep)

        // Enabling allowDisplaySleep swaps assertion to system-only sleep prevention.
        XCTAssertTrue(engine.setAllowDisplaySleep(true))
        XCTAssertEqual(engine.activeSession?.assertionMode, .allowDisplaySleep)
        XCTAssertEqual(engine.activeSession?.startedAt, start)
        XCTAssertEqual(engine.activeSession?.expiresAt, originalExpiry)
        XCTAssertEqual(driver.acquisitions.last?.mode, .allowDisplaySleep)
        XCTAssertEqual(driver.releasedHandles, [firstHandle!])
        XCTAssertEqual(driver.activeHandles.count, 1)

        // Disabling switches back to preventDisplaySleep.
        let secondHandle = engine.activeHandle
        XCTAssertTrue(engine.setAllowDisplaySleep(false))
        XCTAssertEqual(engine.activeSession?.assertionMode, .preventDisplaySleep)
        XCTAssertEqual(driver.acquisitions.last?.mode, .preventDisplaySleep)
        XCTAssertEqual(driver.releasedHandles, [firstHandle!, secondHandle!])
        XCTAssertEqual(driver.activeHandles.count, 1)
    }

    @Test func batteryCutoffEndsSessionOnlyWhenEnabledOnBatteryAndBelowThreshold() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let now = Self.utcDate(hour: 12, minute: 0)

        XCTAssertTrue(engine.start(.indefinite, now: now))

        // Policy off by default: low battery does not stop session.
        XCTAssertFalse(engine.evaluateBattery(KeepAwakeBatteryStatus(percentage: 10, isOnBatteryPower: true)))
        XCTAssertTrue(engine.isActive)

        // Enable 20% threshold: 20% on battery stays active ("drops below X%").
        XCTAssertFalse(engine.setBatteryPolicy(
            KeepAwakeBatteryPolicy(isEnabled: true, minimumPercentage: 20),
            currentBatteryStatus: KeepAwakeBatteryStatus(percentage: 20, isOnBatteryPower: true)
        ))
        XCTAssertTrue(engine.isActive)

        // Below threshold on AC power stays active (plugged in / charging).
        XCTAssertFalse(engine.evaluateBattery(KeepAwakeBatteryStatus(percentage: 15, isOnBatteryPower: false)))
        XCTAssertTrue(engine.isActive)

        // Below threshold on battery power ends session and releases assertion.
        XCTAssertTrue(engine.evaluateBattery(KeepAwakeBatteryStatus(percentage: 19, isOnBatteryPower: true)))
        XCTAssertFalse(engine.isActive)
        XCTAssertEqual(engine.lastEndReason, .lowBattery(percentage: 19, threshold: 20))
        XCTAssertTrue(driver.activeHandles.isEmpty)

        // Starting while already on battery below threshold refuses and does not leak.
        XCTAssertFalse(engine.start(
            .preset(.fifteenMinutes),
            now: now.addingTimeInterval(60),
            batteryStatus: KeepAwakeBatteryStatus(percentage: 15, isOnBatteryPower: true)
        ))
        XCTAssertFalse(engine.isActive)
        XCTAssertTrue(driver.activeHandles.isEmpty)
    }

    @Test func restoreAtLaunchRestoresIndefiniteDurationAndFutureUntilButSkipsExpiredUntil() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let launch = Self.utcDate(day: 15, hour: 10, minute: 0)

        // Indefinite restores.
        XCTAssertTrue(engine.restoreAtLaunch(.indefinite, now: launch))
        XCTAssertEqual(engine.activeSession?.kind, .indefinite)
        engine.prepareForTermination()
        XCTAssertFalse(engine.isActive)
        XCTAssertEqual(engine.lastSavedSession, .indefinite)
        XCTAssertTrue(driver.activeHandles.isEmpty)

        // Preset duration starts a fresh duration from launch.
        XCTAssertTrue(engine.restoreAtLaunch(.preset(.oneHour), now: launch))
        XCTAssertEqual(engine.activeSession?.kind, .preset(.oneHour))
        XCTAssertEqual(engine.activeSession?.expiresAt, launch.addingTimeInterval(3_600))
        engine.prepareForTermination()
        XCTAssertTrue(driver.activeHandles.isEmpty)

        // Future Until restores with the original target date.
        let futureTarget = Self.utcDate(day: 15, hour: 14, minute: 30)
        let futureClock = KeepAwakeClockTime(hour: 14, minute: 30)
        XCTAssertTrue(engine.restoreAtLaunch(
            .until(clockTime: futureClock, targetDate: futureTarget),
            now: launch
        ))
        XCTAssertEqual(engine.activeSession?.kind, .until(futureClock))
        XCTAssertEqual(engine.activeSession?.expiresAt, futureTarget)
        engine.prepareForTermination()
        XCTAssertTrue(driver.activeHandles.isEmpty)

        // Past Until is skipped instead of starting an unexpected next-day session.
        let pastTarget = Self.utcDate(day: 15, hour: 9, minute: 0)
        let pastClock = KeepAwakeClockTime(hour: 9, minute: 0)
        XCTAssertFalse(engine.restoreAtLaunch(
            .until(clockTime: pastClock, targetDate: pastTarget),
            now: launch
        ))
        XCTAssertFalse(engine.isActive)
        XCTAssertTrue(driver.activeHandles.isEmpty)
    }

    @Test func prepareForTerminationReleasesAssertionAndPreservesLastSavedSession() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let now = Self.utcDate(hour: 10, minute: 0)

        XCTAssertTrue(engine.start(.preset(.twoHours), now: now))
        XCTAssertEqual(driver.activeHandles.count, 1)

        engine.prepareForTermination()
        XCTAssertFalse(engine.isActive)
        XCTAssertEqual(engine.lastEndReason, .applicationTerminating)
        XCTAssertEqual(engine.lastSavedSession, .preset(.twoHours))
        XCTAssertTrue(driver.activeHandles.isEmpty)
    }

    @Test func assertionFailureLeavesNoActiveSessionOrLeakedHandle() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let now = Self.utcDate(hour: 10, minute: 0)

        XCTAssertTrue(engine.start(.indefinite, now: now))
        XCTAssertEqual(driver.activeHandles.count, 1)

        driver.shouldFailAcquire = true
        XCTAssertFalse(engine.start(.preset(.oneHour), now: now.addingTimeInterval(5)))
        XCTAssertFalse(engine.isActive)
        XCTAssertEqual(engine.lastEndReason, .assertionFailed)
        XCTAssertTrue(driver.activeHandles.isEmpty)
    }

    @Test func nextTimerIntervalAlignsToMinuteDisplayBoundariesAndExactExpiry() {
        let driver = MockAssertionDriver()
        let engine = KeepAwakeSessionEngine(driver: driver, calendar: Self.utcCalendar)
        let start = Self.utcDate(hour: 10, minute: 0)

        XCTAssertEqual(engine.nextTimerInterval(at: start), nil)

        XCTAssertTrue(engine.start(.indefinite, now: start))
        XCTAssertEqual(engine.nextTimerInterval(at: start), nil)

        XCTAssertTrue(engine.start(.preset(.fifteenMinutes), now: start))
        // Exactly 900s left -> next boundary at 840s (60s away).
        XCTAssertEqual(engine.nextTimerInterval(at: start)!, 60.0, accuracy: 0.001)
        // 899.5s left -> next boundary at 840s (59.5s away).
        XCTAssertEqual(engine.nextTimerInterval(at: start.addingTimeInterval(0.5))!, 59.5, accuracy: 0.001)
        // 61s left -> next boundary at 60s (1s away).
        XCTAssertEqual(engine.nextTimerInterval(at: start.addingTimeInterval(839))!, 1.0, accuracy: 0.001)
        // 60s left -> schedules directly for exact expiry (60s away).
        XCTAssertEqual(engine.nextTimerInterval(at: start.addingTimeInterval(840))!, 60.0, accuracy: 0.001)
        // 12.5s left -> schedules directly for exact expiry (12.5s away).
        XCTAssertEqual(engine.nextTimerInterval(at: start.addingTimeInterval(887.5))!, 12.5, accuracy: 0.001)
        // Already expired -> 0.
        XCTAssertEqual(engine.nextTimerInterval(at: start.addingTimeInterval(900))!, 0.0, accuracy: 0.001)
    }

    @Test func statusSummaryAndRemainingTimeFormatting() {
        let start = Self.utcDate(hour: 10, minute: 0)

        let indefinite = KeepAwakeActiveSession(
            kind: .indefinite,
            startedAt: start,
            expiresAt: nil,
            assertionMode: .preventDisplaySleep
        )
        XCTAssertEqual(
            KeepAwakeFormatter.statusSummary(for: indefinite, now: start),
            "Awake · Indefinitely"
        )

        let fortyTwoMin = KeepAwakeActiveSession(
            kind: .preset(.oneHour),
            startedAt: start,
            expiresAt: start.addingTimeInterval(42 * 60 - 10),
            assertionMode: .preventDisplaySleep
        )
        XCTAssertEqual(
            KeepAwakeFormatter.statusSummary(for: fortyTwoMin, now: start),
            "Awake · 42 min left"
        )

        let allowDisplay = KeepAwakeActiveSession(
            kind: .preset(.oneHour),
            startedAt: start,
            expiresAt: start.addingTimeInterval(42 * 60),
            assertionMode: .allowDisplaySleep
        )
        XCTAssertEqual(
            KeepAwakeFormatter.statusSummary(for: allowDisplay, now: start),
            "Awake · 42 min left · Display may sleep"
        )

        XCTAssertEqual(KeepAwakeFormatter.remainingTimeLabel(3_600), "1 hr left")
        XCTAssertEqual(KeepAwakeFormatter.remainingTimeLabel(5_400), "1 hr 30 min left")
        XCTAssertEqual(KeepAwakeFormatter.remainingTimeLabel(45), "< 1 min left")
        XCTAssertEqual(KeepAwakeFormatter.relativeDurationSummary(7_500), "2 hr 5 min from now")
    }

    @Test func savedSessionCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let samples: [KeepAwakeSavedSession] = [
            .indefinite,
            .preset(.twoHours),
            .duration(seconds: 2_700),
            .until(
                clockTime: KeepAwakeClockTime(hour: 17, minute: 45),
                targetDate: Self.utcDate(day: 15, hour: 17, minute: 45)
            ),
        ]
        for sample in samples {
            let data = try encoder.encode(sample)
            let decoded = try decoder.decode(KeepAwakeSavedSession.self, from: data)
            XCTAssertEqual(decoded, sample)
        }
    }
}
