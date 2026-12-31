//
//  WindowManagerFocusTests.swift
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
import Silica
import SwiftyJSON

private final class FocusTestWindow: WindowType {
    typealias Screen = TestScreen
    typealias WindowID = String

    static var focused: FocusTestWindow?

    private let uuid = UUID().uuidString
    private let cgWindowID = CGWindowID(Int.random(in: 1...10000))
    private let assignedScreen: TestScreen
    private let appPID: pid_t
    private var _frame: CGRect = .zero

    static func currentlyFocused() -> FocusTestWindow? {
        return focused
    }

    init(screen: TestScreen, pid: pid_t = 1001) {
        self.assignedScreen = screen
        self.appPID = pid
    }

    required init?(element: SIAccessibilityElement?) {
        return nil
    }

    func id() -> WindowID { return uuid }
    func cgID() -> CGWindowID { return cgWindowID }
    func frame() -> CGRect { return _frame }
    func screen() -> TestScreen? { return assignedScreen }
    func setFrame(_ frame: CGRect, withThreshold threshold: CGSize) { _frame = frame }
    func isFocused() -> Bool { return Self.focused == self }
    func pid() -> pid_t { return appPID }
    func title() -> String? { return "FocusTestWindow-\(uuid)" }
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

    static func == (lhs: FocusTestWindow, rhs: FocusTestWindow) -> Bool {
        return lhs.id() == rhs.id()
    }
}

private final class FocusTestApplication: ApplicationType {
    typealias Window = FocusTestWindow

    private let appPID: pid_t

    init(pid: pid_t) {
        self.appPID = pid
    }

    required init(runningApplication: NSRunningApplication) {
        self.appPID = runningApplication.processIdentifier
    }

    func title() -> String? { return "FocusTestApp" }
    func windows() -> [FocusTestWindow] { return [] }
    func pid() -> pid_t { return appPID }
    func defaultFloatForWindow(_ window: FocusTestWindow) -> Reliable<DefaultFloat> { return .reliable(.notFloating) }
    func dropWindowsCache() {}
    func observe(notification: String, handler: @escaping SIAXNotificationHandler) -> AXError { return .success }
    func observe(notification: String, window: FocusTestWindow, handler: @escaping SIAXNotificationHandler) -> AXError { return .success }
    func unobserve(notification: String) {}
    func unobserve(notification: String, window: FocusTestWindow) {}

    static func == (lhs: FocusTestApplication, rhs: FocusTestApplication) -> Bool {
        return lhs.appPID == rhs.appPID
    }
}

class WindowManagerFocusTests: QuickSpec {
    override func spec() {
        describe("focus change distribution on application activation") {
            let layoutsKey = ConfigurationKey.layouts.rawValue
            var savedLayouts: Any?
            var screen: TestScreen!
            var windowManager: WindowManager<FocusTestApplication>!

            func screenDescription(for screen: TestScreen, spaceID: Int) -> JSON {
                return JSON([
                    "Display Identifier": screen.screenID()!,
                    "Current Space": ["ManagedSpaceID": spaceID, "uuid": "space-\(spaceID)", "type": 0],
                    "Spaces": [["ManagedSpaceID": spaceID, "uuid": "space-\(spaceID)", "type": 0]]
                ])
            }

            beforeEach {
                savedLayouts = UserDefaults.standard.object(forKey: layoutsKey)
                UserDefaults.standard.set(["bsp"], forKey: layoutsKey)

                FocusTestWindow.focused = nil
                screen = TestScreen(frame: CGRect(x: 0, y: 0, width: 1000, height: 1000))
                TestScreen.screensHaveSeparateSpaces = true
                TestScreen.availableScreens = [screen]
                TestScreen.descriptions = [screenDescription(for: screen, spaceID: 1)]

                let configuration = UserConfiguration(storage: TestConfigurationStorage())
                windowManager = WindowManager<FocusTestApplication>(userConfiguration: configuration)
            }

            afterEach {
                FocusTestWindow.focused = nil
                TestScreen.availableScreens = []
                TestScreen.descriptions = []

                if let savedLayouts {
                    UserDefaults.standard.set(savedLayouts, forKey: layoutsKey)
                } else {
                    UserDefaults.standard.removeObject(forKey: layoutsKey)
                }
            }

            it("distributes focusChanged to layouts when applicationActivated fires for a tracked window") {
                let firstWindow = FocusTestWindow(screen: screen, pid: 1001)
                let secondWindow = FocusTestWindow(screen: screen, pid: 1002)
                windowManager.windows.add(window: firstWindow, atFront: false)
                windowManager.windows.add(window: secondWindow, atFront: false)

                let screenManager = windowManager.screenManager(for: screen)
                expect(screenManager).toNot(beNil())

                FocusTestWindow.focused = secondWindow
                windowManager.applicationActivated(NSObject())

                expect(screenManager?.lastFocusedWindow).to(equal(secondWindow))
                expect(screenManager?.currentLayout?.layoutDescription).to(equal(Optional(secondWindow.id()).debugDescription))
            }

            it("does not emit a duplicate focusChanged when didFocusWindow already fired for the same window") {
                let app = AnyApplication(FocusTestApplication(pid: 1001))
                let window = FocusTestWindow(screen: screen, pid: 1001)
                windowManager.windows.add(window: window, atFront: false)

                let screenManager = windowManager.screenManager(for: screen)
                expect(screenManager).toNot(beNil())

                FocusTestWindow.focused = window
                windowManager.application(app, didFocusWindow: window)
                expect(screenManager?.lastFocusedWindow).to(equal(window))

                // Clear lastFocusedWindow on the screen manager without changing WindowManager's tracked focus;
                // a duplicate focusChanged from applicationActivated would set it back to `window`.
                screenManager?.distributeEvent(.remove(window: window))
                expect(screenManager?.lastFocusedWindow).to(beNil())

                windowManager.applicationActivated(NSObject())
                expect(screenManager?.lastFocusedWindow).to(beNil())
            }

            it("does not distribute focusChanged when applicationActivated fires for an untracked window") {
                let trackedWindow = FocusTestWindow(screen: screen, pid: 1001)
                let untrackedWindow = FocusTestWindow(screen: screen, pid: 1002)
                windowManager.windows.add(window: trackedWindow, atFront: false)

                let screenManager = windowManager.screenManager(for: screen)
                expect(screenManager).toNot(beNil())

                FocusTestWindow.focused = trackedWindow
                windowManager.applicationActivated(NSObject())
                expect(screenManager?.lastFocusedWindow).to(equal(trackedWindow))

                FocusTestWindow.focused = untrackedWindow
                windowManager.applicationActivated(NSObject())
                expect(screenManager?.lastFocusedWindow).to(equal(trackedWindow))
            }

            it("distributes focusChanged when switching back and forth between apps via applicationActivated") {
                let appA = AnyApplication(FocusTestApplication(pid: 1001))
                let windowA = FocusTestWindow(screen: screen, pid: 1001)
                let windowB = FocusTestWindow(screen: screen, pid: 1002)
                windowManager.windows.add(window: windowA, atFront: false)
                windowManager.windows.add(window: windowB, atFront: false)

                let screenManager = windowManager.screenManager(for: screen)
                expect(screenManager).toNot(beNil())

                FocusTestWindow.focused = windowA
                windowManager.application(appA, didFocusWindow: windowA)
                expect(screenManager?.lastFocusedWindow).to(equal(windowA))

                FocusTestWindow.focused = windowB
                windowManager.applicationActivated(NSObject())
                expect(screenManager?.lastFocusedWindow).to(equal(windowB))
                expect(screenManager?.currentLayout?.layoutDescription).to(equal(Optional(windowB.id()).debugDescription))

                FocusTestWindow.focused = windowA
                windowManager.applicationActivated(NSObject())
                expect(screenManager?.lastFocusedWindow).to(equal(windowA))
                expect(screenManager?.currentLayout?.layoutDescription).to(equal(Optional(windowA.id()).debugDescription))
            }
        }
    }
}
