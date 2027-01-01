//
//  CreatedWindowCheck.swift
//  Amethyst
//
//  Created by Don Patterson on 12/8/26.
//  Copyright © 2026 Ian Ynda-Hummel. All rights reserved.
//

import Foundation

/**
 Decides whether to add a window that an application created, a moment after it was created.

 A window that comes to the front, including a native tab that is switched to, makes its application report a new main window within moments of creating it, and the window is added from that report, which also tells a tab switch from a new window. A window that opens without coming to the front reports nothing more, as with all but one of the windows an application restores at launch. Checking each created window again after a short delay adds those windows while leaving the others to the main window report.
 */
enum CreatedWindowCheck: Equatable {
    /// The window is tracked already, because it came to the front.
    case alreadyTracked

    /// The window became its application's main window and waits for focus to tell a tab switch from a new window.
    case awaitingTabDetection

    /// The window is not on screen: it is on a Space that is not showing, minimized, or a tab behind another. A window on another Space is added when its Space is shown.
    case notOnScreen

    /// The window opened without coming to the front and is on screen, so it is added.
    case add

    /// How long after a window is created to check it, which leaves time for the main window and focus reports that follow a window coming to the front.
    static let delay: TimeInterval = 0.5

    init(isTracked: Bool, isAwaitingTabDetection: Bool, isOnScreen: Bool) {
        if isTracked {
            self = .alreadyTracked
        } else if isAwaitingTabDetection {
            self = .awaitingTabDetection
        } else if !isOnScreen {
            self = .notOnScreen
        } else {
            self = .add
        }
    }
}
