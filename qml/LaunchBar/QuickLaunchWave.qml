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
import QtQuick.Shapes

/*
 * LunaCE's wave launcher (WOCE, 2012; opt-in there, on by default here):
 * the launch bar, drawn as a dark hump with its icons on a sine wave
 * peaking under the finger, following it up from the bottom. Lifted, it
 * launches the icon under the finger, or, at the right edge, opens or
 * closes the launcher.
 *
 * Everything is LunaCE's QuickLaunchBar (paintBackground, rearrangeIcons,
 * waveRelease) and SystemUiController::handleMouseEvent, on the TouchPad.
 * Across, the bar is the screen's width, as there. The pixel constants are
 * scaled by k, the launch bar's height over the TouchPad's 100 px.
 *
 * Positions are this item's, which covers the whole screen; the bar's own
 * coordinates, as LunaCE's, have their origin at its middle.
 */
Item {
    id: wave

    //! The launch bar's apps, in its order: [{ appId, icon, title }]
    property var apps: []
    //! The launch bar's launcher button: webOS's sprite, of which the top
    //! half is the button at rest
    property url launcherIcon: Qt.resolvedUrl("../images/launcher/quicklaunch-button-launcher.png")
    property rect launcherIconClip: Qt.rect(0, 0, 64, 64)
    //! The launch bar's height: the TouchPad's was 100 px
    property real barHeight: 100
    //! Where the launch bar's middle is, when it is showing
    property real barCentreY: height - barHeight / 2
    //! The launch bar was showing when it started
    property bool dockWasShown: false

    signal launchApp(string appId)
    signal toggleLauncher()

    readonly property bool up: following
    readonly property bool active: following || hiding.running

    readonly property real k: barHeight / 100
    property bool following: false
    property real fingerX: width / 2
    property real fingerY: height
    //! The bar's middle on the screen
    property real dockCentreY: height + barHeight / 2
    //! LunaCE's m_wavePos: the finger across, from the middle
    readonly property real wavePos: fingerX - width / 2

    // The item area: from the left edge to half the launcher button's width
    // short of its middle, 64 px in from the right (TouchPad: -512 to 416)
    readonly property real buttonX: width / 2 - 64 * k
    readonly property int fullW: Math.floor(width - (64 + 31.5) * k)
    readonly property int halfW: Math.floor(fullW / 2)
    readonly property int count: apps.length

    function iconX(i) { return -width / 2 + Math.floor(halfW / count) + Math.floor(fullW / count) * i; }
    function phase(x) { return Math.sin((x - (wavePos + halfW + 32 * k)) / (halfW / 1.5)); }
    //! Down from the bar's middle: the items' line (15 px), a half again
    //! lower, and 96 px up or down along the wave. In whole pixels at each
    //! step, as LunaCE added them into an int (37, not 37.5, first).
    function iconY(i) { return Math.trunc(Math.trunc(15 * k * 2.5) + phase(iconX(i)) * 96 * k); }
    //! 1.25 at the wave's crest, under the finger, to 0.75 in its trough
    function iconScale(i) { return (phase(iconX(i)) - 4) * -0.25; }

    //! The icon whose slot the finger is in, or -1 past the ends
    readonly property int selected: {
        if (!following) return -1;
        var reach = Math.floor((Math.floor(fullW / count) - 1) / 2);
        for (var i = 0; i < count; ++i)
            if (Math.abs(iconX(i) - wavePos) <= reach) return i;
        return -1;
    }

    // ---- the finger ----

    function start(x, y) {
        hiding.stop();
        following = true;
        opacity = 1;
        fingerX = x;
        fingerY = y;
        dockCentreY = dockWasShown ? barCentreY : height + barHeight / 2;
        // up to the finger as the dock is shown (quickLaunchDuration, 350 ms)
        showing.to = __target(y);
        showing.restart();
    }

    // The bar's middle 16 px above the finger, never above a third of the
    // screen. It moves only once it is not still animating.
    function __target(y) { return Math.max(y, height / 3) - 16 * k; }

    function move(x, y) {
        if (!following) return;
        fingerX = x;
        fingerY = y;
        if (!showing.running)
            dockCentreY = __target(y);
    }

    function end(x, y) {
        if (!following) return;
        move(x, y);
        if (y < height - 1 - 15 * k) {
            if (x < width - 1 - 128 * k) {
                if (selected >= 0)
                    launchApp(apps[selected].appId);
            } else {
                toggleLauncher();
            }
        }
        __hide();
    }

    function cancel() {
        if (!following) return;
        __hide();
    }

    // Always hidden after (signalHideDock): 350 ms down, 200 ms fade, OutCubic
    function __hide() {
        following = false;
        showing.stop();
        hiding.restart();
    }

    visible: active

    NumberAnimation {
        id: showing
        target: wave
        property: "dockCentreY"
        duration: 350
        easing.type: Easing.OutCubic
    }

    ParallelAnimation {
        id: hiding
        NumberAnimation {
            target: wave
            property: "dockCentreY"
            to: wave.height + wave.barHeight / 2
            duration: 350
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: wave
            property: "opacity"
            to: 0
            duration: 200
            easing.type: Easing.OutCubic
        }
    }

    // The bar's coordinates: origin at its middle, under the finger across
    Item {
        id: bar
        x: wave.width / 2
        y: wave.dockCentreY

        // The hump (paintBackground): from the crest over the finger, 1.375
        // bar heights up, down to 1.5 and 2 below, 2.5 half-widths out,
        // shaded across from clear to 200/255 black under the finger.
        Shape {
            id: hump
            objectName: "quickLaunchWaveHump"
            x: wave.wavePos
            readonly property real r: wave.width / 2
            readonly property real crest: -1.375 * wave.barHeight
            readonly property real b3: 1.5 * wave.barHeight
            readonly property real b4: 2 * wave.barHeight

            ShapePath {
                strokeWidth: -1
                fillGradient: LinearGradient {
                    x1: -wave.width; y1: 0; x2: wave.width; y2: 0
                    GradientStop { position: 0.025; color: Qt.rgba(0, 0, 0, 0) }
                    GradientStop { position: 0.1; color: Qt.rgba(0, 0, 0, 50 / 255) }
                    GradientStop { position: 0.25; color: Qt.rgba(0, 0, 0, 160 / 255) }
                    GradientStop { position: 0.5; color: Qt.rgba(0, 0, 0, 200 / 255) }
                    GradientStop { position: 0.75; color: Qt.rgba(0, 0, 0, 160 / 255) }
                    GradientStop { position: 0.9; color: Qt.rgba(0, 0, 0, 50 / 255) }
                    GradientStop { position: 0.975; color: Qt.rgba(0, 0, 0, 0) }
                }
                startX: 0; startY: hump.crest
                PathCubic { control1X: hump.r; control1Y: hump.crest; control2X: hump.r; control2Y: hump.b3; x: 2.5 * hump.r; y: hump.b3 }
                PathLine { x: 2.5 * hump.r; y: hump.b4 }
                PathCubic { control1X: hump.r; control1Y: hump.b4; control2X: hump.r; control2Y: 0; x: 0; y: 0 }
                PathCubic { control1X: -hump.r; control1Y: 0; control2X: -hump.r; control2Y: hump.b4; x: -2.5 * hump.r; y: hump.b4 }
                PathLine { x: -2.5 * hump.r; y: hump.b3 }
                PathCubic { control1X: -hump.r; control1Y: hump.b3; control2X: -hump.r; control2Y: hump.crest; x: 0; y: hump.crest }
            }
        }

        Repeater {
            id: icons
            model: wave.count
            delegate: Item {
                id: icon
                objectName: "quickLaunchWaveIcon"
                readonly property bool isSelected: wave.selected === index
                // centred on (iconX, iconY), 64 px, scaled about its middle
                x: wave.iconX(index) - width / 2
                y: wave.iconY(index) - height / 2
                width: 64 * wave.k
                height: 64 * wave.k
                scale: wave.iconScale(index)

                // launcher-touch-feedback.png, behind the icon under the finger
                Image {
                    objectName: "quickLaunchWaveFeedback"
                    visible: icon.isSelected
                    source: Qt.resolvedUrl("../images/launcher-touch-feedback.png")
                    width: 90 * wave.k
                    height: 90 * wave.k
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -13 * wave.k
                }
                Image {
                    anchors.fill: parent
                    source: wave.apps[index] ? (wave.apps[index].icon || "") : ""
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    smooth: true
                }
            }
        }

        // The launcher button rides the wave too, unscaled
        Image {
            id: launcherButton
            objectName: "quickLaunchWaveLauncher"
            source: wave.launcherIcon
            sourceClipRect: wave.launcherIconClip
            width: 64 * wave.k
            height: 64 * wave.k
            fillMode: Image.PreserveAspectFit
            x: wave.buttonX - width / 2
            y: 22 * wave.k + Math.sin((wave.buttonX - (wave.wavePos + wave.halfW)) / (wave.halfW / 1.5)) * 96 * wave.k - height / 2
        }
    }
}
