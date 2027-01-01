//
//  HotKeyManagerTests.swift
//  Amethyst
//
//  Created by Ian Ynda-Hummel on 4/18/17.
//  Copyright © 2017 Ian Ynda-Hummel. All rights reserved.
//

@testable import Amethyst
import Nimble
import Quick
import Silica

class HotKeyManagerTests: QuickSpec {
    override func spec() {
        describe("hotKeyNameToDefaultsKey") {
            it("has the right number of screens") {
                let keyMapping = HotKeyManager<SIApplication>.hotKeyNameToDefaultsKey()
                let screenCommands = keyMapping.filter { $0[1].hasPrefix(CommandKey.focusScreenPrefix.rawValue) }
                expect(screenCommands.count).to(equal(7))
            }

            it("keeps layout shortcut keys independent of their display names") {
                let keyMapping = HotKeyManager<SIApplication>.hotKeyNameToDefaultsKey()
                let title = keyMapping.first { $0[1] == "select-tall-layout" }?.first
                expect(title).to(contain(TallLayout<TestWindow>.layoutName))
            }

            it("registers a handler for the reset layouts command") {
                let keyMapping = HotKeyManager<SIApplication>.hotKeyNameToDefaultsKey()
                let resetCommands = keyMapping.filter { $0[1] == CommandKey.resetLayouts.rawValue }
                expect(resetCommands.count).to(equal(1))
                expect(resetCommands.first?.first).to(equal(String(localized: "Reset layouts")))
            }
        }
    }
}
