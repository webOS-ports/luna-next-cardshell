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

import QtQuick 2.5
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
    property alias elideLongWords: launcherIcon.elideLongWords
    property alias groupTitleBelowArt: launcherIcon.groupTitleBelowArt
    //! A launcher group's members as JSON, "" for an app (LaunchableAppIcon)
    property alias modelMembers: launcherIcon.groupMembers
    readonly property bool isGroup: launcherIcon.isGroup
    //! An app is being dragged over the middle of this one, long enough that
    //! letting go makes a group of them: lit, as the one the drop will go to
    property bool groupTarget: false
    signal openGroup()

    /*
     * webOS's icon cell, when cellWidth is non-zero: a box at the top left of
     * the item, the rest of which is the gap to the next cell. In it the icon
     * is centred iconLift above the middle, the title follows it, the edit
     * chrome fills the box and the remove badge sits badgeDx, badgeDy from
     * its middle (LunaCE launcher_icon_geom_settings.conf on a tablet,
     * 128 px square; Lunacy's phone layout, 84 x 112). Those offsets are in
     * TouchPad pixels, tpx of which make a pixel here. Zero keeps the shell's
     * own layout, centred in the whole item.
     */
    property real cellWidth: 0
    property real cellHeight: cellWidth
    property real tpx: 1
    property real iconLift: 11
    property real badgeDx: -50
    property real badgeDy: -50
    readonly property bool webOSCell: cellWidth > 0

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
    // A group is no app for the launch bar: it gets its own key, which only
    // the grid takes.
    Drag.keys: isGroup ? [ "launcher-group" ] : [ "launcher-app" ]
    Drag.hotSpot.x: width / 2
    Drag.hotSpot.y: height / 2

    // The chrome an icon wears in edition mode is also what marks the one the
    // trackpad has picked out. It is the shell's existing "this one" look, it
    // costs no new artwork, and it simply sits there - a selection the user is
    // walking across the grid should not be flashing while they do it.
    //
    // In a webOS cell: the art's 128 px square as a nine-slice with 16 px
    // corners, as Lunacy drew it in a phone's taller cell, the corners at the
    // art's own size in TouchPad pixels (a 128 px square is the art itself).
    BorderImage {
        source: Qt.resolvedUrl("../images/launcher/edit-icon-bg.png");
        readonly property real unit: draggableAppIconItem.webOSCell ? draggableAppIconItem.tpx : 1
        transformOrigin: Item.TopLeft
        scale: unit
        x: draggableAppIconItem.webOSCell ? 0 : 3
        y: x
        width: (draggableAppIconItem.webOSCell ? draggableAppIconItem.cellWidth : parent.width - 6) / unit
        height: (draggableAppIconItem.webOSCell ? draggableAppIconItem.cellHeight : parent.height - 6) / unit
        border { left: 16; top: 16; right: 16; bottom: 16 }
        smooth: true
        visible: (draggableAppIconItem.editionMode || draggableAppIconItem.selected) && !draggingActive
    }

    LaunchableAppIcon {
        id: launcherIcon

        anchors {
            horizontalCenter: parent.horizontalCenter
            horizontalCenterOffset: draggableAppIconItem.webOSCell ? (draggableAppIconItem.cellWidth - draggableAppIconItem.width) / 2 : 0
            verticalCenter: parent.verticalCenter
            verticalCenterOffset: draggableAppIconItem.webOSCell
                ? Math.round(draggableAppIconItem.cellHeight / 2 - draggableAppIconItem.iconLift * draggableAppIconItem.tpx - draggableAppIconItem.iconSize / 2)
                  + launcherIcon.height / 2 - draggableAppIconItem.height / 2
                : 0.5*(launcherIcon.height-draggableAppIconItem.iconSize)-Units.gu(1.4)
        }

        showTitle: true

        // In edition mode every icon wears the chrome, so there the selected one
        // is told apart by a glow as well - lit, not pulsing like a drag.
        glow: draggableAppIconItem.draggingActive || draggableAppIconItem.groupTarget ||
              (draggableAppIconItem.selected && draggableAppIconItem.editionMode)
        pulse: draggableAppIconItem.draggingActive

        onStartLaunchApplication: (appId, appParams) => {
            if (draggableAppIconItem.isGroup) draggableAppIconItem.openGroup();
            else draggableAppIconItem.startLaunchApplication(appId, appParams);
        }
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
        x: draggableAppIconItem.webOSCell ? Math.round(draggableAppIconItem.cellWidth / 2 + draggableAppIconItem.badgeDx * draggableAppIconItem.tpx - width / 2)
                                          : parent.width - width
        y: draggableAppIconItem.webOSCell ? Math.round(draggableAppIconItem.cellHeight / 2 + draggableAppIconItem.badgeDy * draggableAppIconItem.tpx - height / 2) : 0
        width: draggableAppIconItem.webOSCell ? Math.round(32 * draggableAppIconItem.tpx) : launcherIcon.width*0.4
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
