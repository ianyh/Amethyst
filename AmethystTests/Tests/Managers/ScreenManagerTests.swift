//
//  ScreenManagerTests.swift
//  AmethystTests
//
//  Created by Ian Ynda-Hummel on 2/11/20.
//  Copyright © 2020 Ian Ynda-Hummel. All rights reserved.
//

@testable import Amethyst
import AppKit
import Nimble
import Quick
import Silica
import SwiftyJSON

private final class TestDelegate: ScreenManagerDelegate {
    typealias Window = TestWindow

    var windows: [TestWindow] = []
    var onReflowDidComplete: (() -> Void)?

    func applyWindowLimit(forScreenManager screenManager: ScreenManager<TestDelegate>, minimizingIn range: (Int) -> Range<Int>) {
        // No-op in tests that do not configure a window limit.
    }

    func activeWindowSet(forScreenManager screenManager: ScreenManager<TestDelegate>, on screen: TestScreen) -> WindowSet<TestWindow> {
        let layoutWindows = windows.map {
            LayoutWindow<TestWindow>(id: $0.id(), frame: $0.frame(), isFocused: $0.isFocused())
        }
        return WindowSet<TestWindow>(
            windows: layoutWindows,
            isWindowWithIDActive: { _ in true },
            isWindowWithIDFloating: { _ in false },
            windowForID: { id in self.windows.first { $0.id() == id } }
        )
    }

    func onReflowInitiation() {}

    func onReflowCompletion() {
        onReflowDidComplete?()
    }
}

private final class RecordingMouseDelegate: MouseStateKeeperDelegate {
    typealias Window = TestWindow

    var recommendedRatios: [(ratio: CGFloat, screen: TestScreen)] = []
    var swappedWindows: [TestWindow] = []
    var onRecommendMainPaneRatio: ((CGFloat, TestScreen) -> Void)?

    func recommendMainPaneRatio(_ ratio: CGFloat, on screen: TestScreen) {
        recommendedRatios.append((ratio, screen))
        onRecommendMainPaneRatio?(ratio, screen)
    }

    func swapDraggedWindowWithDropzone(_ draggedWindow: TestWindow) {
        swappedWindows.append(draggedWindow)
    }
}

class ScreenManagerTests: QuickSpec {
    override func spec() {
        describe("layout HUD") {
            func screenManager(with configuration: UserConfiguration, layoutKey: String = "tall") -> ScreenManager<TestDelegate> {
                configuration.setLayoutKeys([layoutKey])
                let screen = TestScreen(frame: CGRect(origin: .zero, size: CGSize(width: 2000, height: 1000)))
                return ScreenManager<TestDelegate>(screen: screen, delegate: TestDelegate(), userConfiguration: configuration)
            }

            it("names the layout and leaves the description empty while tiling is enabled") {
                let configuration = UserConfiguration(storage: TestConfigurationStorage())
                let content = screenManager(with: configuration).layoutHUDContent()

                expect(content.title).to(equal(TallLayout<TestWindow>.layoutName))
                expect(content.description).to(equal(""))
            }

            it("shows the layout's own description only when the About layouts debug option is on") {
                let storage = TestConfigurationStorage()
                let configuration = UserConfiguration(storage: storage)

                expect(screenManager(with: configuration, layoutKey: "bsp").layoutHUDContent().description).to(equal(""))

                storage.set(true, forKey: .debugLayoutInfo)
                expect(screenManager(with: configuration, layoutKey: "bsp").layoutHUDContent().description).toNot(beEmpty())
            }

            it("says that tiling is disabled under the layout name, whatever the debug option says") {
                let storage = TestConfigurationStorage()
                let configuration = UserConfiguration(storage: storage)
                configuration.tilingEnabled = false

                var content = screenManager(with: configuration, layoutKey: "bsp").layoutHUDContent()
                expect(content.title).to(equal(BinarySpacePartitioningLayout<TestWindow>.layoutName))
                expect(content.description).to(equal(String(localized: "Tiling Disabled")))

                storage.set(true, forKey: .debugLayoutInfo)
                content = screenManager(with: configuration, layoutKey: "bsp").layoutHUDContent()
                expect(content.description).to(equal(String(localized: "Tiling Disabled")))
            }
        }

        describe("layout HUD window") {
            // AppKit allows windows and views to be touched on the main thread only, and the examples may run elsewhere.
            func onMainThread(_ work: () -> Void) {
                if Thread.isMainThread {
                    work()
                } else {
                    DispatchQueue.main.sync(execute: work)
                }
            }

            func descriptionLine(after title: String, description: String) -> (hidden: Bool?, text: String?) {
                var result: (hidden: Bool?, text: String?) = (nil, nil)
                onMainThread {
                    guard let window = LayoutNameWindowController(windowNibName: "LayoutNameWindow").window as? LayoutNameWindow else {
                        return
                    }
                    window.displayNotification(title: title, description: description)
                    result = (window.layoutDescriptionLabel?.isHidden, window.layoutDescriptionLabel?.stringValue)
                }
                return result
            }

            it("hides the description line when there is nothing to say") {
                let line = descriptionLine(after: "Tall", description: "")

                expect(line.hidden).to(beTrue())
            }

            it("shows the description line when there is something to say") {
                let line = descriptionLine(after: "Tall", description: "Tiling Disabled")

                expect(line.hidden).to(beFalse())
                expect(line.text).to(equal("Tiling Disabled"))
            }
        }

        describe("coding") {
            it("decodes layouts") {
                let configuration = UserConfiguration(storage: TestConfigurationStorage())
                configuration.setLayoutKeys(LayoutType<TestWindow>.standardLayoutClasses().map { $0.layoutKey })

                let layouts = LayoutType<TestWindow>.standardLayoutClasses().map { $0.init() }
                let encoder = JSONEncoder()
                let encodedLayouts = layouts.map { ["key": $0.layoutKey.data(using: .utf8)!, "data": try! encoder.encode($0)] }
                let decodedLayouts = try! ScreenManager<TestDelegate>.decodedLayouts(from: encodedLayouts, userConfiguration: configuration)

                expect(decodedLayouts.count).to(equal(layouts.count))
                expect(decodedLayouts.count).to(equal(encodedLayouts.count))
                expect(decodedLayouts.map { $0.layoutKey }).to(equal(layouts.map { $0.layoutKey }))
            }

            it("replaces incorrectly encoded layouts") {
                let configuration = UserConfiguration(storage: TestConfigurationStorage())
                configuration.setLayoutKeys([FullscreenLayout<TestWindow>.layoutKey, TallLayout<TestWindow>.layoutKey])

                let encoder = JSONEncoder()
                let encodedLayouts = [
                    ["key": FullscreenLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(FullscreenLayout<TestWindow>())],
                    ["key": TallLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(["incorrect": "encoding"])]
                ]
                let decodedLayouts = try! ScreenManager<TestDelegate>.decodedLayouts(from: encodedLayouts, userConfiguration: configuration)

                expect {
                    try JSONDecoder().decode(TallLayout<TestWindow>.self, from: encodedLayouts[1]["data"]!)
                }.to(throwError())

                expect(decodedLayouts.count).to(equal(2))
                expect(decodedLayouts.map { $0.layoutKey }).to(equal(configuration.layoutKeys()))
            }

            it("replaces incorrectly keyed layouts") {
                let configuration = UserConfiguration(storage: TestConfigurationStorage())
                configuration.setLayoutKeys([FullscreenLayout<TestWindow>.layoutKey, TallLayout<TestWindow>.layoutKey])

                let encoder = JSONEncoder()
                let encodedLayouts = [
                    ["key": FullscreenLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(FullscreenLayout<TestWindow>())],
                    ["key": FullscreenLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(TallLayout<TestWindow>())]
                ]
                let decodedLayouts = try! ScreenManager<TestDelegate>.decodedLayouts(from: encodedLayouts, userConfiguration: configuration)

                expect(decodedLayouts.count).to(equal(2))
                expect(decodedLayouts.map { $0.layoutKey }).to(equal(configuration.layoutKeys()))
            }

            context("layout list changes") {
                it("maintains encoded layouts on insertions") {
                    let configuration = UserConfiguration(storage: TestConfigurationStorage())
                    configuration.setLayoutKeys([
                        FullscreenLayout<TestWindow>.layoutKey,
                        WideLayout<TestWindow>.layoutKey,
                        TallLayout<TestWindow>.layoutKey
                    ])

                    let encoder = JSONEncoder()
                    let tallLayout = TallLayout<TestWindow>()
                    tallLayout.increaseMainPaneCount()

                    expect(tallLayout.mainPaneCount).to(equal(2))

                    let encodedLayouts = [
                        ["key": FullscreenLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(FullscreenLayout<TestWindow>())],
                        ["key": TallLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(tallLayout)]
                    ]
                    let decodedLayouts = try! ScreenManager<TestDelegate>.decodedLayouts(from: encodedLayouts, userConfiguration: configuration)

                    expect(decodedLayouts.count).to(equal(3))
                    expect(decodedLayouts.map { $0.layoutKey }).to(equal(configuration.layoutKeys()))
                    expect((decodedLayouts.last as? TallLayout<TestWindow>)?.mainPaneCount).to(equal(2))
                }

                it("maintains encoded layouts on appends") {
                    let configuration = UserConfiguration(storage: TestConfigurationStorage())
                    configuration.setLayoutKeys([
                        FullscreenLayout<TestWindow>.layoutKey,
                        TallLayout<TestWindow>.layoutKey,
                        WideLayout<TestWindow>.layoutKey
                    ])

                    let encoder = JSONEncoder()
                    let tallLayout = TallLayout<TestWindow>()
                    tallLayout.increaseMainPaneCount()

                    expect(tallLayout.mainPaneCount).to(equal(2))

                    let encodedLayouts = [
                        ["key": FullscreenLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(FullscreenLayout<TestWindow>())],
                        ["key": TallLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(tallLayout)]
                    ]
                    let decodedLayouts = try! ScreenManager<TestDelegate>.decodedLayouts(from: encodedLayouts, userConfiguration: configuration)

                    expect(decodedLayouts.count).to(equal(3))
                    expect(decodedLayouts.map { $0.layoutKey }).to(equal(configuration.layoutKeys()))
                    expect((decodedLayouts[1] as? TallLayout<TestWindow>)?.mainPaneCount).to(equal(2))
                }

                it("maintains encoded layouts on prepends") {
                    let configuration = UserConfiguration(storage: TestConfigurationStorage())
                    configuration.setLayoutKeys([
                        WideLayout<TestWindow>.layoutKey,
                        FullscreenLayout<TestWindow>.layoutKey,
                        TallLayout<TestWindow>.layoutKey
                    ])

                    let encoder = JSONEncoder()
                    let tallLayout = TallLayout<TestWindow>()
                    tallLayout.increaseMainPaneCount()

                    expect(tallLayout.mainPaneCount).to(equal(2))

                    let encodedLayouts = [
                        ["key": FullscreenLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(FullscreenLayout<TestWindow>())],
                        ["key": TallLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(tallLayout)]
                    ]
                    let decodedLayouts = try! ScreenManager<TestDelegate>.decodedLayouts(from: encodedLayouts, userConfiguration: configuration)

                    expect(decodedLayouts.count).to(equal(3))
                    expect(decodedLayouts.map { $0.layoutKey }).to(equal(configuration.layoutKeys()))
                    expect((decodedLayouts.last as? TallLayout<TestWindow>)?.mainPaneCount).to(equal(2))
                }

                it("maintains existing layouts on deletes") {
                    let configuration = UserConfiguration(storage: TestConfigurationStorage())
                    configuration.setLayoutKeys([
                        WideLayout<TestWindow>.layoutKey,
                        TallLayout<TestWindow>.layoutKey
                    ])

                    let encoder = JSONEncoder()
                    let wideLayout = WideLayout<TestWindow>()
                    let tallLayout = TallLayout<TestWindow>()
                    wideLayout.increaseMainPaneCount()
                    tallLayout.increaseMainPaneCount()

                    expect(wideLayout.mainPaneCount).to(equal(2))
                    expect(tallLayout.mainPaneCount).to(equal(2))

                    let encodedLayouts = [
                        ["key": WideLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(wideLayout)],
                        ["key": FullscreenLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(FullscreenLayout<TestWindow>())],
                        ["key": TallLayout<TestWindow>.layoutKey.data(using: .utf8)!, "data": try! encoder.encode(tallLayout)]
                    ]
                    let decodedLayouts = try! ScreenManager<TestDelegate>.decodedLayouts(from: encodedLayouts, userConfiguration: configuration)

                    expect(decodedLayouts.count).to(equal(2))
                    expect(decodedLayouts.map { $0.layoutKey }).to(equal(configuration.layoutKeys()))
                    expect((decodedLayouts.first as? WideLayout<TestWindow>)?.mainPaneCount).to(equal(2))
                    expect((decodedLayouts.last as? TallLayout<TestWindow>)?.mainPaneCount).to(equal(2))
                }
            }
        }

        describe("mouse resize and drag reflow") {
            afterEach {
                TestScreen.availableScreens = []
                TestScreen.descriptions = []
            }

            func makeScreenManager(layoutKey: String, windows: [TestWindow]) -> (ScreenManager<TestDelegate>, TestScreen, TestDelegate) {
                let configuration = UserConfiguration(storage: TestConfigurationStorage())
                configuration.setLayoutKeys([layoutKey])
                let screen = TestScreen(frame: CGRect(x: 0, y: 0, width: 2000, height: 1000))
                let screenID = screen.screenID()!
                let space = Space(id: 1, type: CGSSpaceTypeUser, uuid: "test-space")
                TestScreen.availableScreens = [screen]
                let spaceDescription: [String: Any] = [
                    "ManagedSpaceID": 1,
                    "type": Int(CGSSpaceTypeUser.rawValue),
                    "uuid": "test-space"
                ]
                TestScreen.descriptions = [
                    JSON([
                        "Display Identifier": screenID,
                        "Current Space": spaceDescription,
                        "Spaces": [spaceDescription]
                    ])
                ]
                let delegate = TestDelegate()
                delegate.windows = windows
                let manager = ScreenManager<TestDelegate>(screen: screen, delegate: delegate, userConfiguration: configuration)
                manager.updateSpace(to: space)
                return (manager, screen, delegate)
            }

            it("snaps a mouse-resized window back to fill the screen in fullscreen layout") {
                let window = TestWindow(element: nil)!
                window.setFrame(CGRect(x: 100, y: 100, width: 800, height: 600), withThreshold: .zero)
                let (manager, screen, delegate) = makeScreenManager(layoutKey: FullscreenLayout<TestWindow>.layoutKey, windows: [window])
                let layout = manager.currentLayout!
                let windowSet = delegate.activeWindowSet(forScreenManager: manager, on: screen)

                let ratio = MouseLayoutInteraction.resizedMainPaneRatio(for: window, in: layout, windowSet: windowSet, on: screen)
                expect(ratio).to(equal(1))

                let mouseDelegate = RecordingMouseDelegate()
                mouseDelegate.onRecommendMainPaneRatio = { ratio, _ in
                    manager.updateCurrentLayout { currentLayout in
                        if let panedLayout = currentLayout as? PanedLayout {
                            panedLayout.recommendMainPaneRatio(ratio)
                        }
                    }
                }
                let mouseStateKeeper = MouseStateKeeper(delegate: mouseDelegate)
                mouseStateKeeper.state = .resizing(screen: screen, ratio: ratio!)

                let mouseUpEvent = NSEvent.mouseEvent(
                    with: .leftMouseUp,
                    location: .zero,
                    modifierFlags: [],
                    timestamp: 0,
                    windowNumber: 0,
                    context: nil,
                    eventNumber: 0,
                    clickCount: 1,
                    pressure: 0
                )!
                mouseStateKeeper.handleMouseEvent(anEvent: mouseUpEvent)

                expect(mouseDelegate.recommendedRatios.count).to(equal(1))
                expect(mouseDelegate.recommendedRatios.first?.screen).to(equal(screen))
                expect(window.frame()).toEventually(equal(screen.adjustedFrame()))
            }

            it("returns a resize ratio for non-paned tiling layouts like BSP") {
                let firstWindow = TestWindow(element: nil)!
                let secondWindow = TestWindow(element: nil)!
                let (manager, screen, delegate) = makeScreenManager(layoutKey: BinarySpacePartitioningLayout<TestWindow>.layoutKey, windows: [firstWindow, secondWindow])
                let layout = manager.currentLayout as! BinarySpacePartitioningLayout<TestWindow>
                layout.updateWithChange(.add(window: firstWindow))
                layout.updateWithChange(.add(window: secondWindow))
                firstWindow.setFrame(CGRect(x: 0, y: 0, width: 600, height: 600), withThreshold: .zero)

                let windowSet = delegate.activeWindowSet(forScreenManager: manager, on: screen)
                let ratio = MouseLayoutInteraction.resizedMainPaneRatio(for: firstWindow, in: layout, windowSet: windowSet, on: screen)
                expect(ratio).to(equal(1))
            }

            it("does not intercept mouse resizes in floating layout") {
                let window = TestWindow(element: nil)!
                let customFrame = CGRect(x: 100, y: 100, width: 800, height: 600)
                window.setFrame(customFrame, withThreshold: .zero)
                let (manager, screen, delegate) = makeScreenManager(layoutKey: FloatingLayout<TestWindow>.layoutKey, windows: [window])
                let layout = manager.currentLayout!
                let windowSet = delegate.activeWindowSet(forScreenManager: manager, on: screen)

                let ratio = MouseLayoutInteraction.resizedMainPaneRatio(for: window, in: layout, windowSet: windowSet, on: screen)
                expect(ratio).to(beNil())
            }

            it("computes implied main pane ratio for paned layouts") {
                let firstWindow = TestWindow(element: nil)!
                let secondWindow = TestWindow(element: nil)!
                let (manager, screen, delegate) = makeScreenManager(layoutKey: TallLayout<TestWindow>.layoutKey, windows: [firstWindow, secondWindow])
                let layout = manager.currentLayout as! TallLayout<TestWindow>
                firstWindow.setFrame(CGRect(x: 0, y: 0, width: 1500, height: 1000), withThreshold: .zero)
                let windowSet = delegate.activeWindowSet(forScreenManager: manager, on: screen)

                let ratio = MouseLayoutInteraction.resizedMainPaneRatio(for: firstWindow, in: layout, windowSet: windowSet, on: screen)
                expect(ratio).to(beCloseTo(0.75))
            }

            it("reflows when a window is dragged and dropped onto its own tile in fullscreen layout") {
                let window = TestWindow(element: nil)!
                window.setFrame(CGRect(x: 200, y: 200, width: 800, height: 600), withThreshold: .zero)
                let (manager, screen, delegate) = makeScreenManager(layoutKey: FullscreenLayout<TestWindow>.layoutKey, windows: [window])
                let layout = manager.currentLayout!
                let windowSet = delegate.activeWindowSet(forScreenManager: manager, on: screen)

                let action = MouseLayoutInteraction.dropAction(
                    for: window,
                    at: CGPoint(x: 500, y: 500),
                    in: layout,
                    windowSet: windowSet,
                    on: screen
                )
                expect(action).to(equal(.reflow))
            }

            it("swaps when a dragged window is dropped onto another window tile") {
                let firstWindow = TestWindow(element: nil)!
                let secondWindow = TestWindow(element: nil)!
                let (manager, screen, delegate) = makeScreenManager(layoutKey: TallLayout<TestWindow>.layoutKey, windows: [firstWindow, secondWindow])
                let layout = manager.currentLayout!
                let windowSet = delegate.activeWindowSet(forScreenManager: manager, on: screen)

                let action = MouseLayoutInteraction.dropAction(
                    for: firstWindow,
                    at: CGPoint(x: 1500, y: 500),
                    in: layout,
                    windowSet: windowSet,
                    on: screen
                )
                expect(action).to(equal(.swap(firstWindow, secondWindow)))
            }

            it("ignores drag drops in floating layout when there is no swap target") {
                let window = TestWindow(element: nil)!
                window.setFrame(CGRect(x: 200, y: 200, width: 800, height: 600), withThreshold: .zero)
                let (manager, screen, delegate) = makeScreenManager(layoutKey: FloatingLayout<TestWindow>.layoutKey, windows: [window])
                let layout = manager.currentLayout!
                let windowSet = delegate.activeWindowSet(forScreenManager: manager, on: screen)

                let action = MouseLayoutInteraction.dropAction(
                    for: window,
                    at: CGPoint(x: 500, y: 500),
                    in: layout,
                    windowSet: windowSet,
                    on: screen
                )
                expect(action).to(equal(.ignore))
            }
        }
    }
}
