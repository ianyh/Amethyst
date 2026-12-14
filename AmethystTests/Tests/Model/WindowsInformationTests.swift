//
//  WindowsInformationTests.swift
//  AmethystTests
//
//  Created by Don Patterson on 11/12/26.
//  Copyright © 2026 Ian Ynda-Hummel. All rights reserved.
//

@testable import Amethyst
import Foundation
import Nimble
import Quick

class WindowsInformationTests: QuickSpec {
    override func spec() {
        describe("nearest point of a rect") {
            let rect = CGRect(x: 100, y: -1570, width: 1277, height: 1566)

            it("is the point itself when it lies inside") {
                let inside = CGPoint(x: 500, y: -1000)
                expect(rect.nearestPoint(to: inside)).to(equal(inside))
            }

            it("is the point itself on the left and top edges") {
                let onEdges = CGPoint(x: 100, y: -1570)
                expect(rect.nearestPoint(to: onEdges)).to(equal(onEdges))
            }

            it("lands a hair inside the right and bottom edges, which the rect does not contain") {
                let onEdges = CGPoint(x: 1377, y: -4)
                let nearest = rect.nearestPoint(to: onEdges)
                expect(nearest).to(equal(CGPoint(x: CGFloat(1377).nextDown, y: CGFloat(-4).nextDown)))
                expect(rect.contains(nearest)).to(beTrue())
            }

            it("drops straight down onto the top edge from above") {
                expect(rect.nearestPoint(to: CGPoint(x: 900, y: -1590))).to(equal(CGPoint(x: 900, y: -1570)))
            }

            it("moves sideways to just inside the nearest side edge") {
                expect(rect.nearestPoint(to: CGPoint(x: 1500, y: -800))).to(equal(CGPoint(x: CGFloat(1377).nextDown, y: -800)))
                expect(rect.nearestPoint(to: CGPoint(x: 20, y: -800))).to(equal(CGPoint(x: 100, y: -800)))
            }

            it("is the corner when the point is past both edges") {
                expect(rect.nearestPoint(to: CGPoint(x: -50, y: -1700))).to(equal(CGPoint(x: 100, y: -1570)))
                expect(rect.nearestPoint(to: CGPoint(x: 2000, y: 300))).to(equal(CGPoint(x: CGFloat(1377).nextDown, y: CGFloat(-4).nextDown)))
            }

            it("is contained by the rect on every side") {
                let outside = [CGPoint(x: 900, y: -1590), CGPoint(x: 900, y: 20), CGPoint(x: 20, y: -800), CGPoint(x: 1500, y: -800)]
                for point in outside {
                    expect(rect.contains(rect.nearestPoint(to: point))).to(beTrue())
                }
            }

            it("leaves the point alone for a null or empty rect") {
                let point = CGPoint(x: 5, y: 6)
                expect(CGRect.null.nearestPoint(to: point)).to(equal(point))
                expect(CGRect(x: 100, y: 100, width: 0, height: 50).nearestPoint(to: point)).to(equal(point))
            }
        }

        describe("drop point of a window dropped over no window") {
            // A window held at the bottom of a 30-point menu bar on a 3840x1600 display whose top-left corner is at -962,-1600.
            let window = CGRect(x: 100, y: -1570, width: 1277, height: 1566)
            let pointerInMenuBar = CGPoint(x: 900, y: -1590)

            it("is the top edge of the window under the pointer when the tiles start at the menu bar") {
                let tiledArea = CGRect(x: -962, y: -1570, width: 3840, height: 1570)
                let dropPoint = window.dropPoint(nearest: pointerInMenuBar, within: tiledArea)
                expect(dropPoint).to(equal(CGPoint(x: 900, y: -1570)))
                expect(tiledArea.contains(dropPoint)).to(beTrue())
            }

            it("lies inside the tiles when window margins leave a gap below the menu bar") {
                let tiledArea = CGRect(x: -961, y: -1569, width: 3838, height: 1568)
                expect(tiledArea.contains(window.nearestPoint(to: pointerInMenuBar))).to(beFalse())

                let dropPoint = window.dropPoint(nearest: pointerInMenuBar, within: tiledArea)
                expect(dropPoint).to(equal(CGPoint(x: 900, y: -1569)))
                expect(tiledArea.contains(dropPoint)).to(beTrue())
            }

            it("is the pointer itself when it lies over the window inside the tiles") {
                let tiledArea = CGRect(x: -961, y: -1569, width: 3838, height: 1568)
                let pointer = CGPoint(x: 500, y: -1000)
                expect(window.dropPoint(nearest: pointer, within: tiledArea)).to(equal(pointer))
            }
        }
    }
}
