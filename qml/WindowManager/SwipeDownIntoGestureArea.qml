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
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>
 */

import QtQuick 2.12
import LunaNext.Common 0.1

/*
 * The swipe down of the legacy gesture area: a finger put down on the screen
 * and lifted in the gesture area, more than 10 px lower and having moved more
 * down than sideways (CheckDownGesture in hidd's libhidtouchpanel, the same
 * on every webOS phone). The screen and the gesture area were one touch
 * panel there, so the finger went on doing whatever it did on the screen
 * meanwhile, and the swipe down came on top of that at the lift.
 *
 * Lay this over everything. It only watches: a PointHandler holds a passive
 * grab, so every touch still reaches whatever is under it. A swipe down that
 * starts in the gesture area is the area's own, not this one's.
 */
Item {
    id: swipeDownRoot

    property Item gestureArea

    //! 10 px of a Pre3, at its grid unit of 10.
    readonly property real minDistance: Units.gu(1)

    //! The finger now down would make a swipe down if lifted here. It stays
    //! true until the lift has been handled by everything under this, which
    //! may come after it: a card dragged down into the gesture area goes back
    //! into its place then instead of being thrown away.
    readonly property bool comingIn: _comingIn
    property bool _comingIn: false
    property bool _canceled: false

    signal swipeDown()

    enabled: !!gestureArea && gestureArea.visible

    function _update() {
        var top = gestureArea.mapToItem(swipeDownRoot, 0, 0).y;
        var from = watcher.point.pressPosition;
        var to = watcher.point.position;
        var dy = to.y - from.y;
        _comingIn = from.y < top && to.y >= top &&
                    dy > minDistance && Math.abs(to.x - from.x) < dy;
    }

    PointHandler {
        id: watcher

        onPointChanged: {
            if (watcher.active)
                swipeDownRoot._update();
        }
        onActiveChanged: {
            if (watcher.active) {
                swipeDownRoot._canceled = false;
                return;
            }
            swipeDownRoot._update();
            if (swipeDownRoot._comingIn && !swipeDownRoot._canceled)
                swipeDownRoot.swipeDown();
            Qt.callLater(function() { swipeDownRoot._comingIn = false; });
        }
        onCanceled: {
            swipeDownRoot._canceled = true;
            swipeDownRoot._comingIn = false;
        }
    }
}
