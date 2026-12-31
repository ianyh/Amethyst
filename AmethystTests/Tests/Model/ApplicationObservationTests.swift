//
//  ApplicationObservationTests.swift
//  AmethystTests
//
//  Created by Amethyst Contributors on 12/31/26.
//  Copyright © 2026 Ian Ynda-Hummel. All rights reserved.
//

@testable import Amethyst
import AppKit
import Foundation
import Nimble
import Quick
import RxSwift
import Silica

/// A window type whose `init?(element:)` mirrors `AXWindow` by returning `nil`
/// when the notification element is not an `AXWindow`.
private final class ObservationTestWindow: WindowType {
    typealias Screen = TestScreen
    typealias WindowID = String

    static var focused: ObservationTestWindow?

    private let uuid = UUID().uuidString
    private let cgWindowID = CGWindowID(Int.random(in: 1...10000))
    private var _frame: CGRect = .zero

    static func currentlyFocused() -> ObservationTestWindow? {
        return focused
    }

    init() {}

    required init?(element: SIAccessibilityElement?) {
        return nil
    }

    func id() -> WindowID { return uuid }
    func cgID() -> CGWindowID { return cgWindowID }
    func frame() -> CGRect { return _frame }
    func screen() -> TestScreen? { return nil }
    func setFrame(_ frame: CGRect, withThreshold threshold: CGSize) { _frame = frame }
    func isFocused() -> Bool { return Self.focused == self }
    func pid() -> pid_t { return 4242 }
    func title() -> String? { return "ObservationTestWindow" }
    func shouldBeManaged() -> Bool { return true }
    func shouldFloat() -> Bool { return false }
    func isActive() -> Bool { return true }
    @discardableResult func focus() -> Bool { return true }
    @discardableResult func minimize() -> Bool { return false }
    func moveScaled(to screen: TestScreen) {}
    func isOnScreen() -> Bool { return true }
    func move(toSpace space: UInt) {}
    func move(toSpaceAtIndex space: UInt) {}
    func move(toSpace spaceID: CGSSpaceID) {}

    static func == (lhs: ObservationTestWindow, rhs: ObservationTestWindow) -> Bool {
        return lhs.id() == rhs.id()
    }
}

private final class ObservationTestApplication: ApplicationType {
    typealias Window = ObservationTestWindow

    private let appPID: pid_t
    var handlers: [String: SIAXNotificationHandler] = [:]

    init(pid: pid_t) {
        self.appPID = pid
    }

    required init(runningApplication: NSRunningApplication) {
        self.appPID = runningApplication.processIdentifier
    }

    func title() -> String? { return "TestApp" }
    func windows() -> [ObservationTestWindow] { return [] }
    func pid() -> pid_t { return appPID }
    func defaultFloatForWindow(_ window: ObservationTestWindow) -> Reliable<DefaultFloat> { return .reliable(.notFloating) }
    func dropWindowsCache() {}

    func observe(notification: String, handler: @escaping SIAXNotificationHandler) -> AXError {
        handlers[notification] = handler
        return .success
    }

    func observe(notification: String, window: ObservationTestWindow, handler: @escaping SIAXNotificationHandler) -> AXError {
        handlers[notification] = handler
        return .success
    }

    func unobserve(notification: String) {
        handlers.removeValue(forKey: notification)
    }

    func unobserve(notification: String, window: ObservationTestWindow) {
        handlers.removeValue(forKey: notification)
    }

    static func == (lhs: ObservationTestApplication, rhs: ObservationTestApplication) -> Bool {
        return lhs.appPID == rhs.appPID
    }
}

private final class RecordingObservationDelegate: ApplicationObservationDelegate {
    typealias Application = ObservationTestApplication

    var activatedCount = 0
    var focusedWindows: [ObservationTestWindow] = []
    var movedWindows: [ObservationTestWindow] = []

    func application(_ application: AnyApplication<ObservationTestApplication>, didAddWindow window: ObservationTestWindow) {}
    func application(_ application: AnyApplication<ObservationTestApplication>, didRemoveWindow window: ObservationTestWindow) {}
    func application(_ application: AnyApplication<ObservationTestApplication>, didFocusWindow window: ObservationTestWindow) {
        focusedWindows.append(window)
    }
    func application(_ application: AnyApplication<ObservationTestApplication>, didFindPotentiallyNewWindow window: ObservationTestWindow) {}
    func application(_ application: AnyApplication<ObservationTestApplication>, didMoveWindow window: ObservationTestWindow) {
        movedWindows.append(window)
    }
    func application(_ application: AnyApplication<ObservationTestApplication>, didResizeWindow window: ObservationTestWindow) {}
    func applicationDidActivate(_ application: AnyApplication<ObservationTestApplication>) {
        activatedCount += 1
    }
}

class ApplicationObservationTests: QuickSpec {
    override func spec() {
        describe("application observation") {
            var app: ObservationTestApplication!
            var delegate: RecordingObservationDelegate!
            var disposeBag: DisposeBag!

            beforeEach {
                ObservationTestWindow.focused = nil
                app = ObservationTestApplication(pid: 4242)
                delegate = RecordingObservationDelegate()
                disposeBag = DisposeBag()

                let observation = ApplicationObservation(application: AnyApplication(app), delegate: delegate)
                observation.addObservers().subscribe().disposed(by: disposeBag)
            }

            afterEach {
                ObservationTestWindow.focused = nil
            }

            it("delivers applicationDidActivate even when the notification element is not an AXWindow") {
                let handler = app.handlers[kAXApplicationActivatedNotification]
                expect(handler).toNot(beNil())

                let appElement = SIAccessibilityElement(axElement: AXUIElementCreateApplication(app.pid()))
                handler?(appElement)

                expect(delegate.activatedCount).toEventually(equal(1))
            }

            it("delivers didFocusWindow with currentlyFocused even when the notification element is not an AXWindow") {
                let focusedWindow = ObservationTestWindow()
                ObservationTestWindow.focused = focusedWindow

                let handler = app.handlers[kAXFocusedWindowChangedNotification]
                expect(handler).toNot(beNil())

                let appElement = SIAccessibilityElement(axElement: AXUIElementCreateApplication(app.pid()))
                handler?(appElement)

                expect(delegate.focusedWindows).toEventually(equal([focusedWindow]))
            }

            it("ignores window-specific notifications when the notification element is not an AXWindow") {
                let handler = app.handlers[kAXWindowMovedNotification]
                expect(handler).toNot(beNil())

                let appElement = SIAccessibilityElement(axElement: AXUIElementCreateApplication(app.pid()))
                handler?(appElement)

                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                expect(delegate.movedWindows).to(beEmpty())
            }
        }
    }
}
