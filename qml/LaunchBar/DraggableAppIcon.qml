/*
 * Copyright (C) 2013 Christophe Chapuis <chris.chapuis@gmail.com>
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

Item {
    id: draggableAppIconItem

    property bool editionMode: false
    property bool draggingActive: false

    //! Picked out by the trackpad or the arrow keys. Wears the same glow as an
    //! icon being dragged, because it means the same thing: this is the one the
    //! next thing you do will happen to.
    property bool selected: false

    property alias iconWidth: launcherIcon.width
    property alias iconSize: launcherIcon.iconSize
    property alias titleSpacing: launcherIcon.titleSpacing
    property alias titlePixelSize: launcherIcon.titlePixelSize
    property alias titleFontFamily: launcherIcon.titleFontFamily
    property alias titleLineHeight: launcherIcon.titleLineHeight

    /*
     * webOS's icon cell, when non-zero: a square of this size at the top left
     * of the item, the rest of which is the gap to the next cell. In it the
     * icon is centred 11/128 above the middle, the title follows it, and the
     * edit chrome fills the square (LunaCE launcher_icon_geom_settings.conf).
     * Zero keeps the shell's own layout, centred in the whole item.
     */
    property real cellBox: 0
    readonly property real cellUnit: cellBox / 128

    property int modelIndex: -1
    property alias modelTitle: launcherIcon.appTitle
    property alias modelIcon: launcherIcon.appIcon
    property alias modelId: launcherIcon.appId
    property alias modelParams:  launcherIcon.appParams
    // default launchPointId can't be removed, see
    //  https://github.com/webOS-ports/luna-appmanager/blob/master/Src/base/application/ApplicationManager.cpp#L2111
    property string modelLaunchPointId: modelId + "_default"
    property bool modelRemovable: false
    property bool modelHideable: false // don't use this right now

    signal startLaunchApplication(string appId, var appParams)
    signal removeAppLauncher(string appId)
    signal hideAppLauncher(string appId)

    Drag.active: draggableAppIconItem.draggingActive
    Drag.source: draggableAppIconItem
    // The launch bar takes these (LaunchBar's launcherAppDropArea); the grid's
    // own drop areas set no keys and take anything.
    Drag.keys: [ "launcher-app" ]
    Drag.hotSpot.x: width / 2
    Drag.hotSpot.y: height / 2

    // The chrome an icon wears in edition mode is also what marks the one the
    // trackpad has picked out. It is the shell's existing "this one" look, it
    // costs no new artwork, and it simply sits there - a selection the user is
    // walking across the grid should not be flashing while they do it.
    Image {
        source: Qt.resolvedUrl("../images/launcher/edit-icon-bg.png");
        x: draggableAppIconItem.cellBox > 0 ? 0 : 3
        y: x
        width: draggableAppIconItem.cellBox > 0 ? draggableAppIconItem.cellBox : parent.width - 6
        height: draggableAppIconItem.cellBox > 0 ? draggableAppIconItem.cellBox : parent.height - 6
        fillMode: Image.Stretch
        visible: (draggableAppIconItem.editionMode || draggableAppIconItem.selected) && !draggingActive
    }

    LaunchableAppIcon {
        id: launcherIcon

        anchors {
            horizontalCenter: parent.horizontalCenter
            horizontalCenterOffset: draggableAppIconItem.cellBox > 0 ? (draggableAppIconItem.cellBox - draggableAppIconItem.width) / 2 : 0
            verticalCenter: parent.verticalCenter
            verticalCenterOffset: draggableAppIconItem.cellBox > 0
                ? Math.round(draggableAppIconItem.cellBox / 2 - 11 * draggableAppIconItem.cellUnit - draggableAppIconItem.iconSize / 2)
                  + launcherIcon.height / 2 - draggableAppIconItem.height / 2
                : 0.5*(launcherIcon.height-draggableAppIconItem.iconSize)-Units.gu(1.4)
        }

        showTitle: true

        // In edition mode every icon wears the chrome, so there the selected one
        // is told apart by a glow as well - lit, not pulsing like a drag.
        glow: draggableAppIconItem.draggingActive ||
              (draggableAppIconItem.selected && draggableAppIconItem.editionMode)
        pulse: draggableAppIconItem.draggingActive

        onStartLaunchApplication: (appId, appParams) => draggableAppIconItem.startLaunchApplication(appId, appParams);
    }

    // App uninstall/remove icon
    Image {
        id: removeAppButton
        property bool highlight: false
        property string iconFile: draggableAppIconItem.modelRemovable ?
                                       ( "edit-button-delete" + (highlight?"-highlight":"")) :
                                       ( "edit-button-remove" + (highlight?"-highlight":""))
        source: Qt.resolvedUrl("../images/launcher/"+iconFile+".png");
        // webOS put the 32 px badge's centre 50 px up and left of the cell's
        x: draggableAppIconItem.cellBox > 0 ? Math.round(draggableAppIconItem.cellBox / 2 - 50 * draggableAppIconItem.cellUnit - width / 2)
                                            : parent.width - width
        y: draggableAppIconItem.cellBox > 0 ? x : 0
        width: draggableAppIconItem.cellBox > 0 ? Math.round(32 * draggableAppIconItem.cellUnit) : launcherIcon.width*0.4
        height: width
        fillMode: Image.PreserveAspectFit
        visible: draggableAppIconItem.editionMode && !draggingActive &&
                 (draggableAppIconItem.modelRemovable || draggableAppIconItem.modelHideable)

        MouseArea {
            anchors.fill: parent
            onClicked: {
                removeAppButton.highlight = true;
                if( draggableAppIconItem.modelRemovable ) {
                    draggableAppIconItem.removeAppLauncher(draggableAppIconItem.modelId);
                }
                else if( draggableAppIconItem.modelHideable ) {
                    draggableAppIconItem.hideAppLauncher(draggableAppIconItem.modelLaunchPointId);
                }
            }
        }
    }
}
