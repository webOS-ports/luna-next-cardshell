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

import QtQuick 2.15
import LunaNext.Common 0.1

import "LaunchParams.js" as LaunchParams
import "../AppTweaks"

/*
 * A launcher group, opened (LunaCE groupoverlay.cpp): the launcher dimmed, and
 * a panel of the group's members under its name. Cells are 136 px (the 128 px
 * icon cell and 8 more; LunaCE's floor is 110), up to four across - or as many
 * as a phone's width holds - and sixteen shown, under a 44 px title row in
 * Prelude 22 px bold, 18 px of padding round it all. The panel and the dim are
 * the rename dialog's. It grows out of the group's icon, from 0.85 and faded
 * in, over 160 ms OutCubic, and shrinks back over 130 ms InCubic.
 *
 * A tap on a member launches it (lit while the panel closes); holding one for
 * 700 ms puts it back on the page, beside the group; a tap on the name renames
 * the group; a tap beside the panel closes it. Sizes are in TouchPad pixels,
 * times tpx.
 */
Item {
    id: overlay

    property real tpx: 1
    property string groupId: ""
    property string name: ""
    //! [{ id, title, icon, params, removable }]
    property var members: []
    //! Where the group's icon is, in this item: the panel grows out of it
    property point origin: Qt.point(width / 2, height / 2)
    readonly property bool showing: groupId !== ""

    signal launchMember(string appId, var appParams)
    signal popOutMember(string appId)
    signal renameRequested()

    function open(id, groupName, groupMembers, from) {
        groupId = id;
        name = groupName;
        members = groupMembers;
        origin = from;
        __launching = "";
        closeAnim.stop();
        openAnim.restart();
    }
    function close() {
        if (!showing || closeAnim.running)
            return;
        memberHold.stop();
        openAnim.stop();
        closeAnim.restart();
    }

    property real progress: 0
    property string __launching: ""
    readonly property real __cell: 136 * tpx
    readonly property real __padding: 18 * tpx
    readonly property real __titleHeight: 44 * tpx
    readonly property var __shown: members.slice(0, 16)
    readonly property int __maxColumns: Math.min(4, Math.max(1, Math.floor((width - 2 * __padding) / __cell)))
    readonly property int __columns: Math.max(1, Math.min(__shown.length, __maxColumns))
    readonly property int __rows: Math.max(1, Math.ceil(__shown.length / __columns))

    visible: showing
    z: 900

    NumberAnimation {
        id: openAnim
        target: overlay; property: "progress"; to: 1
        duration: AppTweaks.disableAnimations ? 0 : 160
        easing.type: Easing.OutCubic
    }
    SequentialAnimation {
        id: closeAnim
        NumberAnimation {
            target: overlay; property: "progress"; to: 0
            duration: AppTweaks.disableAnimations ? 0 : 130
            easing.type: Easing.InCubic
        }
        ScriptAction { script: { overlay.groupId = ""; overlay.__launching = ""; } }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 120 / 255 * overlay.progress)
    }
    MouseArea {
        anchors.fill: parent
        onClicked: overlay.close()
    }

    Item {
        // scaled about the group's icon
        anchors.fill: parent
        opacity: overlay.progress
        transform: Scale {
            origin.x: overlay.origin.x
            origin.y: overlay.origin.y
            xScale: 0.85 + 0.15 * overlay.progress
            yScale: xScale
        }

        Rectangle {
            id: panel
            objectName: "groupPanel"
            width: overlay.__columns * overlay.__cell + 2 * overlay.__padding
            height: overlay.__rows * overlay.__cell + overlay.__titleHeight + 2 * overlay.__padding
            x: Math.round((overlay.width - width) / 2)
            y: Math.round((overlay.height - height) / 2)
            radius: 12 * overlay.tpx
            color: Qt.rgba(25 / 255, 25 / 255, 25 / 255, 235 / 255)
            border.width: 1.5 * overlay.tpx
            border.color: Qt.rgba(1, 1, 1, 90 / 255)

            MouseArea { anchors.fill: parent }

            Text {
                id: title
                objectName: "groupTitle"
                x: overlay.__padding
                y: overlay.__padding / 2
                width: parent.width - 2 * overlay.__padding
                height: overlay.__titleHeight
                text: overlay.name
                color: Qt.rgba(1, 1, 1, 235 / 255)
                font.family: "Prelude"
                font.bold: true
                font.pixelSize: 22 * overlay.tpx
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                MouseArea {
                    anchors.fill: parent
                    onClicked: overlay.renameRequested()
                }
            }

            Repeater {
                model: overlay.__shown
                delegate: Item {
                    id: member
                    objectName: "groupMember_" + modelData.id
                    readonly property real iconSize: 64 * overlay.tpx
                    x: overlay.__padding + (index % overlay.__columns) * overlay.__cell
                    y: title.y + title.height + Math.floor(index / overlay.__columns) * overlay.__cell
                    width: overlay.__cell
                    height: overlay.__cell

                    LaunchableAppIcon {
                        // the icon 11 px above the cell's middle, the title 2 px under it
                        x: Math.round((member.width - width) / 2)
                        y: Math.round(member.height / 2 - 11 * overlay.tpx - member.iconSize / 2)
                        width: 100 * overlay.tpx
                        iconSize: member.iconSize
                        appIcon: modelData.icon
                        appTitle: modelData.title
                        appId: modelData.id
                        showTitle: true
                        titleSpacing: 2 * overlay.tpx
                        titlePixelSize: 14 * overlay.tpx
                        titleFontFamily: "Prelude"
                        glow: overlay.__launching === modelData.id
                        pulse: false
                        enabled: false
                    }

                    MouseArea {
                        anchors.fill: parent
                        onPressed: { memberHold.didPop = false; memberHold.appId = modelData.id; memberHold.restart(); }
                        onCanceled: memberHold.stop()
                        onReleased: function(mouse) {
                            memberHold.stop();
                            if (memberHold.didPop) return;
                            if (!contains(Qt.point(mouse.x, mouse.y))) return;
                            overlay.__launching = modelData.id;
                            overlay.launchMember(modelData.id, LaunchParams.fromModel(modelData.params));
                            overlay.close();
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: memberHold
        interval: 700
        property string appId: ""
        property bool didPop: false
        onTriggered: {
            didPop = true;
            overlay.popOutMember(appId);
        }
    }
}
