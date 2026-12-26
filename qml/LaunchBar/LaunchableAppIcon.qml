/*
 * Copyright (C) 2013 Christophe Chapuis <chris.chapuis@gmail.com>
 * Copyright (C) 2013 Simon Busch <morphis@gravedo.de>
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

import "LauncherTabs.js" as LauncherTabs
import "../Utils"

Item {
    id: launchableAppIcon

    property string appIcon
    property string appTitle
    property string appId
    property var appParams: ({})
    property bool showTitle: false

    property real iconSize: 64
    //! The title's look; the defaults are the shell's own, the tablet
    //! launcher sets webOS's (Prelude bold, 2 px under the icon)
    property real titleSpacing: 0
    property real titlePixelSize: Units.gu(1.4)
    property string titleFontFamily: Qt.application.font.family
    //! Distance between the baselines of the title's lines; 0 is the font's own
    property real titleLineHeight: 0
    //! A word too wide for the title is elided on its own line rather than
    //! broken anywhere, as on Lunacy's phone: its narrower label met such
    //! words often, and "AccuWeathe" over "r" read as two words.
    property bool elideLongWords: false
    //! A launcher group's members, as JSON ([{ id, title, icon }]); "" for an
    //! app. A group shows GroupIcon's art in place of an icon, 68 / 64 of the
    //! icon size round the icon's centre.
    property string groupMembers: ""
    readonly property bool isGroup: groupMembers.length > 0
    readonly property var __members: {
        if (!isGroup) return [];
        try { return JSON.parse(groupMembers); } catch (e) { return []; }
    }
    //! Lunacy's phone: the title goes under the group's art, which stands
    //! taller than an icon, rather than under where an icon would end
    property bool groupTitleBelowArt: false
    readonly property real __groupArtSize: Math.round(iconSize * 68 / 64)
    property bool glow: false
    //! Whether that glow breathes. A dragged icon does, to say it is in flight;
    //! anything else stays lit, because a highlight the user is moving around
    //! flickers under the thumb rather than reads as a cue.
    property bool pulse: true

    // Android apps run inside Waydroid but keep their own Android icon, so mark them
    readonly property bool isAndroidApp: LauncherTabs.needsAndroidBadge(launchableAppIcon.appId)

    signal startLaunchApplication(string appId, var appParams)

    height: appIconColumn.height

    Column {
        id: appIconColumn

        width: parent.width
        spacing: launchableAppIcon.titleSpacing +
                 (launchableAppIcon.isGroup && launchableAppIcon.groupTitleBelowArt ? (launchableAppIcon.__groupArtSize - iconSize) / 2 : 0)

        Item {
            width: iconSize
            height: iconSize
            anchors.horizontalCenter: parent.horizontalCenter

            // Behind the icon, so it reaches round it and shows through it
            IconGlow {
                id: glowingIcon
                anchors.centerIn: parent
                width: launchableAppIcon.isGroup ? launchableAppIcon.__groupArtSize : parent.width
                height: width
                visible: glow
                radius: launchableAppIcon.pulse ? 4 : 12
                color: "white"
                source: launchableAppIcon.isGroup ? groupArt : appIconImage

                SequentialAnimation on radius {
                    running: glow && launchableAppIcon.pulse
                    loops: Animation.Infinite
                    NumberAnimation {
                        from: 4; to: 20
                        duration: 500
                    }
                    NumberAnimation {
                        from: 20; to: 4
                        duration: 500
                    }
                }
            }

            Image {
                id: appIconImage
                anchors.fill: parent

                fillMode: Image.PreserveAspectFit

                sourceSize.height: height
                sourceSize.width: width
                visible: !launchableAppIcon.isGroup
                source: launchableAppIcon.isGroup ? "" : FileUtils.exists(launchableAppIcon.appIcon) ? launchableAppIcon.appIcon : Qt.resolvedUrl("../images/default-app-icon.png")
            }

            GroupIcon {
                id: groupArt
                visible: launchableAppIcon.isGroup
                anchors.centerIn: parent
                width: launchableAppIcon.__groupArtSize
                height: width
                members: launchableAppIcon.__members
            }
        }

        Text {
            id: titleText
            width: parent.width
            visible: launchableAppIcon.showTitle
            anchors.horizontalCenter: parent.horizontalCenter
            color: "white"
            text: launchableAppIcon.elideLongWords ? launchableAppIcon.__elideWords(launchableAppIcon.appTitle, width, titleMetrics.font) : launchableAppIcon.appTitle
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            font.pixelSize: launchableAppIcon.titlePixelSize
            font.family: launchableAppIcon.titleFontFamily
            font.bold: true
            lineHeightMode: launchableAppIcon.titleLineHeight > 0 ? Text.FixedHeight : Text.ProportionalHeight
            lineHeight: launchableAppIcon.titleLineHeight > 0 ? launchableAppIcon.titleLineHeight : 1.0
            maximumLineCount: 2
            elide: Text.ElideRight
        }
    }

    FontMetrics {
        id: titleMetrics
        font: titleText.font
    }
    //! font is what the words are measured in: named so that the title is
    //! worked out again when it changes, which a call to titleMetrics alone
    //! does not ask for
    function __elideWords(title, width, font) {
        if (!title || width <= 0)
            return title;
        return String(title).split(" ").map(function(word) {
            return titleMetrics.advanceWidth(word) > width ? titleMetrics.elidedText(word, Qt.ElideRight, width) : word;
        }).join(" ");
    }

    // Waydroid badge, overlaid on the bottom right corner of the app icon
    Image {
        id: androidBadge
        visible: launchableAppIcon.isAndroidApp
        source: Qt.resolvedUrl("../images/launcher/waydroid-badge.png")

        width: Math.round(launchableAppIcon.iconSize * 0.36)
        height: width
        sourceSize.width: width
        sourceSize.height: height
        fillMode: Image.PreserveAspectFit
        smooth: true

        // appIconImage is not a sibling, so place the badge in the bottom right
        // corner of the square the icon occupies at the top of the column
        anchors {
            horizontalCenter: appIconColumn.horizontalCenter
            horizontalCenterOffset: Math.round((launchableAppIcon.iconSize - width) / 2)
            top: appIconColumn.top
            topMargin: Math.round(launchableAppIcon.iconSize - height)
        }
    }

    MouseArea {
        anchors.fill: appIconColumn
        onClicked:  startLaunchApplication(launchableAppIcon.appId, launchableAppIcon.appParams);
    }
}
