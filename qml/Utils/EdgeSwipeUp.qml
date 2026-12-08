/*
 * Copyright (C) 2026 Herman van Hazendonk <github.com@herrie.org>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>
 */

import QtQuick

/*
 * A finger drawn up from the left or right edge of the screen: the trigger
 * for LunaCE's wave launcher. A finger that went down within `border` of an
 * edge counts once it is `distance` above where it went down, and at most
 * 60 degrees from straight up from there - also up and in, away from the
 * edge, as a thumb from the corner goes, flat at first and curving up. From
 * then on it follows the finger anywhere until it lifts.
 *
 * LunaCE (SystemUiController::handleMouseEvent) also wanted the finger still
 * within the border by then, and more up than across: on a phone a thumb
 * was most of the time already out of it.
 *
 * Unlike LunaCE, which ate every press in its 15 px border while the option
 * was on, the touch stays with whatever is under it - an application at the
 * edge of the screen - until it has counted: the strips only watch (a passive
 * grab) and take the touch over then, and what had it gets a cancel. A
 * Flickable of the shell's own that took the touch on the way up keeps it;
 * the shell has to stop that one itself (the launcher is disabled while the
 * wave is up). Touch only, as LunaCE's.
 *
 * Positions in the signals are the scene's.
 */
Item {
    id: edges

    //! How far in from either edge a finger counts as at it (LunaCE: 30 px,
    //! twice kGestureBorderSize)
    property real border: 30
    //! How far up before it counts (LunaCE: 30 px)
    property real distance: 30
    //! The most across for each pixel up: tan(60 degrees)
    readonly property real slope: Math.sqrt(3)

    signal started(real sceneX, real sceneY)
    signal moved(real sceneX, real sceneY)
    signal ended(real sceneX, real sceneY)
    signal canceled()

    readonly property bool active: leftStrip.active || rightStrip.active

    component Strip: Item {
        id: strip
        property bool atRight: false
        readonly property bool active: waving

        // The finger has counted: started() has gone out, and moved() and
        // ended() or canceled() follow
        property bool waving: false
        property real lastX: 0
        property real lastY: 0
        property bool wasCanceled: false

        x: atRight ? edges.width - width : 0
        width: edges.border
        height: edges.height

        // Follows the finger: a passive grab, which keeps hearing it whoever
        // has the touch - also a Flickable of the shell's own (the launcher)
        // that took it on its own way up, which a DragHandler stops hearing.
        PointHandler {
            id: watch
            acceptedDevices: PointerDevice.TouchScreen

            onActiveChanged: {
                if (active) {
                    strip.waving = false;
                    strip.wasCanceled = false;
                    return;
                }
                take.armed = false;
                if (strip.waving) {
                    strip.waving = false;
                    if (strip.wasCanceled)
                        edges.canceled();
                    else
                        edges.ended(strip.lastX, strip.lastY);
                }
            }

            onCanceled: (point) => { strip.wasCanceled = true; }

            onPointChanged: {
                if (!active)
                    return;
                strip.lastX = point.scenePosition.x;
                strip.lastY = point.scenePosition.y;
                if (strip.waving) {
                    edges.moved(strip.lastX, strip.lastY);
                    return;
                }
                var at = edges.mapFromItem(null, point.scenePosition.x, point.scenePosition.y);
                var from = edges.mapFromItem(null, point.scenePressPosition.x, point.scenePressPosition.y);
                var dx = at.x - from.x, dy = at.y - from.y;
                if (dy < -edges.distance && Math.abs(dx) <= -dy * edges.slope) {
                    strip.waving = true;
                    take.armed = true;
                    edges.started(strip.lastX, strip.lastY);
                }
            }
        }

        // Takes the touch from what has it - an application - once it has
        // counted: until then no drag is far enough for it to.
        DragHandler {
            id: take
            target: null
            acceptedDevices: PointerDevice.TouchScreen
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            property bool armed: false
            // 32767 is the most it takes, far more than any screen
            dragThreshold: armed ? 0 : 32767
        }
    }

    Strip { id: leftStrip }
    Strip { id: rightStrip; atRight: true }
}
