//
//  CreatedWindowCheckTests.swift
//  AmethystTests
//
//  Created by Don Patterson on 12/8/26.
//  Copyright © 2026 Ian Ynda-Hummel. All rights reserved.
//

@testable import Amethyst
import Foundation
import Nimble
import Quick

class CreatedWindowCheckTests: QuickSpec {
    override func spec() {
        describe("a window checked a moment after it was created") {
            it("is added when it is untracked, not waiting for tab detection, and on screen") {
                expect(CreatedWindowCheck(isTracked: false, isAwaitingTabDetection: false, isOnScreen: true)).to(equal(.add))
            }

            it("is left alone when it came to the front and is tracked already") {
                expect(CreatedWindowCheck(isTracked: true, isAwaitingTabDetection: false, isOnScreen: true)).to(equal(.alreadyTracked))
                expect(CreatedWindowCheck(isTracked: true, isAwaitingTabDetection: true, isOnScreen: false)).to(equal(.alreadyTracked))
            }

            it("is left to tab detection when it became the main window and waits for focus") {
                expect(CreatedWindowCheck(isTracked: false, isAwaitingTabDetection: true, isOnScreen: true)).to(equal(.awaitingTabDetection))
                expect(CreatedWindowCheck(isTracked: false, isAwaitingTabDetection: true, isOnScreen: false)).to(equal(.awaitingTabDetection))
            }

            it("is not added while it is not on screen, as on a Space that is not showing or as a tab behind another") {
                expect(CreatedWindowCheck(isTracked: false, isAwaitingTabDetection: false, isOnScreen: false)).to(equal(.notOnScreen))
            }

            it("is checked after less than a second, long enough for the reports that follow a window coming to the front") {
                expect(CreatedWindowCheck.delay).to(beGreaterThan(0.1))
                expect(CreatedWindowCheck.delay).to(beLessThan(1))
            }
        }
    }
}
