//
//  WindowsInformation.swift
//  Amethyst
//
//  Created by Ian Ynda-Hummel on 5/15/16.
//  Copyright © 2016 Ian Ynda-Hummel. All rights reserved.
//

import ApplicationServices
import Foundation
import Silica

extension CGRect {
    func approximatelyEqual(to otherRect: CGRect, within tolerance: CGRect) -> Bool {
        return abs(origin.x - otherRect.origin.x) < tolerance.origin.x &&
        abs(origin.y - otherRect.origin.y) < tolerance.origin.y &&
        abs(width - otherRect.width) < tolerance.width &&
        abs(height - otherRect.height) < tolerance.height
    }

    /// The point of the rect closest to `point`: the point itself when it lies inside, otherwise the nearest point the rect still contains. `contains` takes in the left and top edges but not the right and bottom ones, so a point past those lands a hair inside them. A null or empty rect has no points, so `point` comes back unchanged.
    func nearestPoint(to point: CGPoint) -> CGPoint {
        guard !isEmpty else {
            return point
        }

        return CGPoint(x: min(max(point.x, minX), maxX.nextDown), y: min(max(point.y, minY), maxY.nextDown))
    }

    /// Where a window with this frame lands when dropped with the pointer at `pointer` over no window: the window's point nearest to the pointer, pulled into `tiledArea`, the area the layout tiles. A window dragged against the menu bar stops there while the pointer carries on, and window margins leave a gap between the menu bar and the tiles.
    func dropPoint(nearest pointer: CGPoint, within tiledArea: CGRect) -> CGPoint {
        return tiledArea.nearestPoint(to: nearestPoint(to: pointer))
    }
}

/// What a dragged window lands on when it is dropped.
enum DropTarget<Window: Equatable>: Equatable {
    /// Another window, to swap places with.
    case window(Window)
    /// The dragged window's own tile.
    case ownTile
    /// No window.
    case nothing

    /**
     Finds what `draggedWindow` lands on: the window under the pointer, or when there is none, the window under the dragged window's point nearest to the pointer inside the tiled area.

     - Parameters:
         - draggedWindow: The window that was dropped.
         - frame: The dragged window's frame.
         - pointer: Where the pointer was when the window was dropped.
         - tiledArea: The area the layout tiles on the dragged window's screen.
         - windowUnder: The window whose tile or frame holds a point, if any.
     */
    init(dropping draggedWindow: Window, frame: CGRect, at pointer: CGPoint, tiledArea: CGRect, windowUnder: (CGPoint) -> Window?) {
        var dropPoints = [pointer]
        let nearestPoint = frame.dropPoint(nearest: pointer, within: tiledArea)
        if nearestPoint != pointer {
            dropPoints.append(nearestPoint)
        }

        // The first point with a window under it settles the drop, even when that window is the dragged one on its own tile: the nearest point stands in for the pointer only when nothing lies under the pointer.
        for dropPoint in dropPoints {
            if let target = windowUnder(dropPoint) {
                self = target == draggedWindow ? .ownTile : .window(target)
                return
            }
        }

        self = .nothing
    }
}

struct WindowsInformation<Window: WindowType> {
    let ids: Set<CGWindowID>
    let descriptions: CGWindowsInfo<Window>?

    init?(windows: [Window]) {
        guard let descriptions = CGWindowsInfo<Window>(options: .optionOnScreenOnly, windowID: CGWindowID(0)) else {
            return nil
        }

        self.ids = Set(windows.map { $0.cgID() })
        self.descriptions = descriptions
    }
}

extension WindowsInformation {
    // convert Window objects to CGWindowIDs.
    // additionally, return the full set of window descriptions (which is unsorted and may contain extra windows)
    fileprivate static func windowInformation(_ windows: [Window]) -> (IDs: Set<CGWindowID>, descriptions: [[String: AnyObject]]?) {
        let ids = Set(windows.map { $0.cgID() })
        return (IDs: ids, descriptions: CGWindowsInfo<Window>(options: .optionOnScreenOnly, windowID: CGWindowID(0))?.descriptions)
    }

    fileprivate static func onScreenWindowsAtPoint(_ point: CGPoint,
                                                   withIDs windowIDs: Set<CGWindowID>,
                                                   withDescriptions windowDescriptions: [[String: AnyObject]]) -> [[String: AnyObject]] {
        var ret: [[String: AnyObject]] = []

        // build a list of windows at this point
        for windowDescription in windowDescriptions {
            guard let windowID = (windowDescription[kCGWindowNumber as String] as? NSNumber).flatMap({ CGWindowID($0.intValue) }),
                windowIDs.contains(windowID) else {
                continue
            }

            // only consider windows with bounds
            guard let windowFrameDictionary = windowDescription[kCGWindowBounds as String] as? [String: Any] else {
                continue
            }

            // only consider window bounds that contain the given point
            let windowFrame = CGRect(dictionaryRepresentation: windowFrameDictionary as CFDictionary)!
            guard windowFrame.contains(point) else {
                continue
            }
            ret.append(windowDescription)
        }

        return ret
    }

    // if there are several windows at a given screen point, take the top one
    static func topWindowForScreenAtPoint(_ point: CGPoint, withWindows windows: [Window]) -> Window? {
        let (ids, maybeWindowDescriptions) = windowInformation(windows)
        guard let windowDescriptions = maybeWindowDescriptions, !windowDescriptions.isEmpty else {
            return nil
        }

        let windowsAtPoint = onScreenWindowsAtPoint(point, withIDs: ids, withDescriptions: windowDescriptions)

        guard !windowsAtPoint.isEmpty else {
            return nil
        }

        guard windowsAtPoint.count > 1 else {
            return windowInWindows(windows, withCGWindowDescription: windowsAtPoint[0])
        }

        var windowToFocus: [String: AnyObject]?
        var minCount = windowDescriptions.count
        for windowDescription in windowsAtPoint {
            guard let windowID = windowDescription[kCGWindowNumber as String] as? NSNumber else {
                continue
            }

            guard let windowsAboveWindow = CGWindowsInfo<Window>(options: .optionOnScreenAboveWindow, windowID: windowID.uint32Value) else {
                continue
            }

            if windowsAboveWindow.descriptions.count < minCount {
                windowToFocus = windowDescription
                minCount = windowsAboveWindow.descriptions.count
            }
        }

        guard let windowDictionaryToFocus = windowToFocus else {
            return nil
        }

        return windowInWindows(windows, withCGWindowDescription: windowDictionaryToFocus)
    }

    // get the first window at a certain point, excluding one specific window from consideration
    static func alternateWindowForScreenAtPoint(_ point: CGPoint, withWindows windows: [Window], butNot ignoreWindow: Window?) -> Window? {
        // only consider windows on this screen
        let (ids, maybeWindowDescriptions) = windowInformation(windows)
        guard let windowDescriptions = maybeWindowDescriptions, !windowDescriptions.isEmpty else {
            return nil
        }

        let windowsAtPoint = onScreenWindowsAtPoint(point, withIDs: ids, withDescriptions: windowDescriptions)

        for windowDescription in windowsAtPoint {
            if let window = windowInWindows(windows, withCGWindowDescription: windowDescription) {
                if let ignored = ignoreWindow, window != ignored {
                    return window
                }
            }
        }

        return nil
    }

    // find a window based on its window description within an array of Window objects
    static func windowInWindows(_ windows: [Window], withCGWindowDescription windowDescription: [String: AnyObject]) -> Window? {
        let potentialWindows = windows.filter {
            guard let windowOwnerPID = windowDescription[kCGWindowOwnerPID as String] as? NSNumber else {
                return false
            }

            guard windowOwnerPID.int32Value == $0.pid() else {
                return false
            }

            guard let boundsDictionary = windowDescription[kCGWindowBounds as String] as? [String: Any] else {
                return false
            }

            let windowFrame = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary)!

            guard windowFrame.equalTo($0.frame()) else {
                return false
            }

            return true
        }

        guard potentialWindows.count > 1 else {
            return potentialWindows.first
        }

        return potentialWindows.first {
            guard let describedTitle = windowDescription[kCGWindowName as String] as? String else {
                return false
            }

            let describedOwner = windowDescription[kCGWindowOwnerName as String] as? String
            let describedOwnedTitle = describedOwner.flatMap { "\(describedTitle) - \($0)" }

            return describedTitle == $0.title() || describedOwnedTitle == $0.title()
        }
    }
}
