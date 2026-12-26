/*
 * Copyright (C) 2026 codepoet80 (LuneOS contributors)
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
import LunaNext.Common 0.1

/*
 * The art a launcher group shows in place of an app icon (LunaCE
 * groupicon.cpp, renderCompositePmo): a 68 px rounded backplate - radius 8, a
 * shadow 1.5 px down, a vertical grey gradient and a 2 px white border - with
 * the first members on it as 26 px thumbnails, 2 by 2, 6 px in. Past four
 * members the fourth place says "+N" instead. The sizes are LunaCE's, scaled
 * with the item: it is drawn 68 / 64 of the icon size, as LunaCE drew it
 * round a 64 px icon.
 */
Item {
    id: groupIcon

    //! [{ id, title, icon }]
    property var members: []
    readonly property real k: width / 68

    Rectangle {
        // the shadow: the plate 1.5 px down
        x: 1 * groupIcon.k
        y: 2.5 * groupIcon.k
        width: 66 * groupIcon.k
        height: 65 * groupIcon.k
        radius: 8 * groupIcon.k
        color: Qt.rgba(0, 0, 0, 120 / 255)
    }
    Rectangle {
        // the plate, its 2 px border straddling the plate's edge as LunaCE's stroke does
        x: 0
        y: 0
        width: 68 * groupIcon.k
        height: 67 * groupIcon.k
        radius: 9 * groupIcon.k
        border.width: 2 * groupIcon.k
        border.color: Qt.rgba(1, 1, 1, 95 / 255)
        gradient: Gradient {
            GradientStop { position: 0.0;  color: Qt.rgba(111 / 255, 111 / 255, 116 / 255, 160 / 255) }
            GradientStop { position: 0.35; color: Qt.rgba(61 / 255, 61 / 255, 66 / 255, 150 / 255) }
            GradientStop { position: 1.0;  color: Qt.rgba(36 / 255, 36 / 255, 38 / 255, 170 / 255) }
        }
    }

    Repeater {
        model: Math.min(groupIcon.members.length, 4)
        delegate: Item {
            readonly property bool overflow: groupIcon.members.length > 4 && index === 3
            x: (6 + (index % 2) * 30) * groupIcon.k
            y: (6 + Math.floor(index / 2) * 30) * groupIcon.k
            width: 26 * groupIcon.k
            height: width

            Image {
                anchors.fill: parent
                visible: !parent.overflow
                fillMode: Image.PreserveAspectFit
                smooth: true
                sourceSize.width: width
                sourceSize.height: height
                source: {
                    var icon = groupIcon.members[index] ? groupIcon.members[index].icon : "";
                    return icon && FileUtils.exists(icon) ? icon : Qt.resolvedUrl("../images/default-app-icon.png");
                }
            }
            Text {
                anchors.centerIn: parent
                visible: parent.overflow
                text: "+" + (groupIcon.members.length - 3)
                color: Qt.rgba(1, 1, 1, 220 / 255)
                font.family: "Prelude"
                font.bold: true
                font.pixelSize: 14 * groupIcon.k
            }
        }
    }
}
