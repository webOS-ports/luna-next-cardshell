/*
 * Copyright (C) 2027 webOS Ports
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

import QtQuick 2.0

import "."

/*
 * A BorderImage of webOS's art, at the size webOS drew it. BorderImage draws
 * its corners one image pixel to one screen pixel, so on a dense screen they
 * came out too small. Here it is laid out in webOS's pixels and scaled.
 */
Item {
    id: art

    // With Qt.resolvedUrl(): a relative path would be looked up from here
    property alias source: image.source
    readonly property alias status: image.status
    property alias border: image.border
    // Pixels of the image to one of webOS's, for art redrawn larger
    property real density: 1

    BorderImage {
        id: image
        width: art.width / scale
        height: art.height / scale
        // Not px(1), which may be rounded to whole pixels
        scale: WebOSPx.px(1000) / 1000 / art.density
        transformOrigin: Item.TopLeft
        smooth: true
    }
}
