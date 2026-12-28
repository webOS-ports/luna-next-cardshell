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
import QtQuick.Effects

/*
 * webOS 2.2.4's quick launch, the "moustache dock" (a swipe up from the
 * gesture area, held): the launch bar's icons along a dark band that follows
 * the finger. Lifted over an icon, it launches.
 *
 * Everything here is webOS 2.2.4's LunaSysMgr (OverlayWindowManager's
 * moustache state, DockWindow::drawDragged), on the Pre3's 480x800 screen,
 * in Pre3 pixels scaled to this item's width (s). Item and slot sizes, the
 * band, the V of the icons, the column that is highlighted, the label, and
 * the animations are its numbers. The band is drawn here, after the Pre3's
 * quick_launch_stash.png (924x248, its edges and alpha measured); the glow
 * is Open webOS's quick_launch_highlight.png (Apache 2.0).
 *
 * Positions are this item's; it spans the screen above the gesture area,
 * whose top is the Pre3's screen bottom.
 */
Item {
    id: stache

    //! The launch bar's apps, in its order: [{ appId, icon, title }]. The
    //! launcher comes after them, as on 2.2.4.
    property var apps: []
    //! The launch bar's launcher button: webOS's sprite, of which the top
    //! half is the button at rest
    property url launcherIcon: Qt.resolvedUrl("../images/launcher/quicklaunch-button-launcher.png")
    property rect launcherIconClip: Qt.rect(0, 0, 64, 64)
    property string launcherTitle: "Launcher"
    //! The top of the space the dock may go up to (2.2.4's positive space)
    property real topLimit: 0
    //! The launch bar was showing when it started: it goes back there after
    property bool dockWasShown: false

    signal launchApp(string appId)
    signal toggleLauncher()

    //! Following the finger: the launch bar is hidden meanwhile, as 2.2.4's
    //! dock was what became the moustache
    readonly property bool up: mode !== 0
    //! Up, or on its way back down
    readonly property bool active: up || ending.running

    readonly property real s: width / 480
    //! 0 off, 1 following the finger, 2 locked to it (setStacheMode)
    property int mode: 0
    property real fingerX: width / 2
    property real fingerY: height
    //! The middle of 2.2.4's 480x280 dock window, on the screen
    property real dockCentreY: height + 63 * s
    readonly property real dockTop: dockCentreY - 140 * s

    readonly property var items: apps.concat([{ "appId": "", "launcher": true, "icon": launcherIcon, "title": launcherTitle }])
    readonly property int count: items.length

    //! A slot's middle across: 62 to 418 on the Pre3, evenly (89 apart for five)
    function slotCentre(i) {
        return count < 2 ? width / 2 : (62 + 356 * i / (count - 1)) * s;
    }
    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

    //! Where the band's middle is: under the finger, between the end slots
    readonly property real curveX: clamp(fingerX, slotCentre(0), slotCentre(count - 1))

    //! The item under the finger: equal columns across the screen, once
    //! locked and above 50 px off the bottom (coordToDockPointIndex)
    readonly property int highlight: mode === 2 && fingerY < height - 50 * s
                                     ? clamp(Math.floor(fingerX / (Math.floor(480 / count) * s)), 0, count - 1) : -1

    //! An icon by how far its slot is from the band's middle, d, in Pre3
    //! pixels: down 0.35 px and smaller by 0.128 (at 3/4, by 1.5) per px
    function iconSize(d) { return Math.floor(((3 * Math.floor(76.8 - 0.128 * d)) >> 2) * 1.5) * s; }
    function iconTop(d) { return dockTop + (52 + Math.floor(0.35 * d)) * s; }

    // ---- the finger ----

    function start(x, y) {
        ending.stop();
        dockCentreY = height + (dockWasShown ? -63 : 63) * s;
        mode = 1;
        fade.to = 1;
        fade.duration = 200;
        fade.restart();
        move(x, y);
    }

    function move(x, y) {
        if (mode === 0) return;
        fingerX = x;
        fingerY = y;
        var target = clamp(y - 54 * s, topLimit + 140 * s, height);
        if (mode === 1 && Math.abs(target - dockCentreY) <= 9 * s && y < height - 50 * s)
            mode = 2;
        if (mode === 2) {
            slide.stop();
            dockCentreY = target;
        } else {
            slide.to = target;
            slide.restart();
        }
    }

    function end(x, y) {
        if (mode === 0) return;
        move(x, y);
        var item = highlight >= 0 ? items[highlight] : null;
        var toBar = dockWasShown;
        if (item) {
            if (item.launcher) {
                toggleLauncher();
            } else {
                launchApp(item.appId);
                toBar = false;
            }
        }
        __finish(toBar);
    }

    function cancel() {
        if (mode === 0) return;
        __finish(dockWasShown);
    }

    // Back to the launch bar (slotAnimateShowDock: down to it at the last
    // speed, 150 ms OutCubic), or away (slotAnimateHideDock: 350 ms down,
    // OutCubic). Either way it fades in 200 ms: the launch bar comes back
    // under it, rather than this drawing the bar again.
    function __finish(toBar) {
        mode = 0;
        slide.stop();
        fade.stop();
        endMove.to = height + (toBar ? -63 : 63) * s;
        endMove.duration = toBar ? 150 : 350;
        ending.restart();
    }

    opacity: 0
    visible: active

    NumberAnimation {
        id: slide
        target: stache
        property: "dockCentreY"
        duration: 150
        easing.type: Easing.OutCubic
    }

    NumberAnimation {
        id: fade
        target: stache
        property: "opacity"
        easing.type: Easing.OutCubic
    }

    ParallelAnimation {
        id: ending
        NumberAnimation {
            id: endMove
            target: stache
            property: "dockCentreY"
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: stache
            property: "opacity"
            to: 0
            duration: 200
            easing.type: Easing.OutCubic
        }
    }

    // ---- the band ----

    // quick_launch_stash.png, 924x248 Pre3 px, drawn 1:1 at the dock's top
    // + 32, its middle 12 px right of curveX. Its edges where its alpha is
    // half the column's most, every 33 px from the end to the middle.
    readonly property var __bandTop: [180, 177, 172, 164, 153, 137, 119, 99, 78, 59, 44, 32, 25, 23]
    readonly property var __bandBottom: [229, 227, 223, 218, 210, 201, 190, 177, 164, 153, 145, 138, 134, 132]

    Item {
        id: band
        objectName: "quickLaunchBand"
        width: 924
        height: 248
        transformOrigin: Item.TopLeft
        scale: stache.s
        x: stache.curveX + 12 * stache.s - 462 * stache.s
        y: stache.dockTop + 32 * stache.s

        Shape {
            id: bandShape
            anchors.fill: parent
            // Its soft edges: about 16 px from clear to full
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blurMax: 16
                blur: 0.5
            }

            ShapePath {
                strokeWidth: -1
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: 924; y2: 0
                    // The column's most alpha, from the end to the middle (of 255)
                    GradientStop { position: 0.000; color: Qt.rgba(0, 0, 0, 0) }
                    GradientStop { position: 0.036; color: Qt.rgba(0, 0, 0, 90 / 255) }
                    GradientStop { position: 0.107; color: Qt.rgba(0, 0, 0, 120 / 255) }
                    GradientStop { position: 0.179; color: Qt.rgba(0, 0, 0, 162 / 255) }
                    GradientStop { position: 0.250; color: Qt.rgba(0, 0, 0, 181 / 255) }
                    GradientStop { position: 0.321; color: Qt.rgba(0, 0, 0, 194 / 255) }
                    GradientStop { position: 0.357; color: Qt.rgba(0, 0, 0, 195 / 255) }
                    GradientStop { position: 0.643; color: Qt.rgba(0, 0, 0, 195 / 255) }
                    GradientStop { position: 0.679; color: Qt.rgba(0, 0, 0, 194 / 255) }
                    GradientStop { position: 0.750; color: Qt.rgba(0, 0, 0, 181 / 255) }
                    GradientStop { position: 0.821; color: Qt.rgba(0, 0, 0, 162 / 255) }
                    GradientStop { position: 0.893; color: Qt.rgba(0, 0, 0, 120 / 255) }
                    GradientStop { position: 0.964; color: Qt.rgba(0, 0, 0, 90 / 255) }
                    GradientStop { position: 1.000; color: Qt.rgba(0, 0, 0, 0) }
                }
                PathPolyline {
                    path: {
                        var pts = [], top = stache.__bandTop, bottom = stache.__bandBottom, i;
                        var last = top.length - 1;
                        pts.push(Qt.point(0, top[0]));
                        for (i = 0; i <= last; ++i) pts.push(Qt.point(33 * (i + 1), top[i]));
                        for (i = last - 1; i >= 0; --i) pts.push(Qt.point(924 - 33 * (i + 1), top[i]));
                        pts.push(Qt.point(924, top[0]));
                        pts.push(Qt.point(924, bottom[0]));
                        for (i = 0; i <= last; ++i) pts.push(Qt.point(924 - 33 * (i + 1), bottom[i]));
                        for (i = last - 1; i >= 0; --i) pts.push(Qt.point(33 * (i + 1), bottom[i]));
                        pts.push(Qt.point(0, bottom[0]));
                        return pts;
                    }
                }
            }
        }
    }

    // ---- the icons ----

    Repeater {
        id: icons
        model: stache.count
        delegate: Item {
            id: icon
            objectName: "quickLaunchIcon"
            readonly property var item: stache.items[index]
            readonly property real d: Math.abs(stache.slotCentre(index) - stache.curveX) / stache.s
            readonly property real size: stache.iconSize(d)
            // left-anchored on its slot, as 2.2.4 drew them
            x: stache.slotCentre(index) - 36 * stache.s
            y: stache.iconTop(d)
            width: size
            height: size

            Image {
                anchors.fill: parent
                source: icon.item.icon || ""
                sourceClipRect: icon.item.launcher ? stache.launcherIconClip : undefined
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
            }
        }
    }

    // The glow over the item under the finger, at its size
    Image {
        id: glow
        objectName: "quickLaunchGlow"
        readonly property Item over: stache.highlight >= 0 ? icons.itemAt(stache.highlight) : null
        visible: !!over
        source: Qt.resolvedUrl("../images/quick_launch_highlight.png")
        x: over ? over.x : 0
        y: over ? over.y : 0
        width: over ? over.width : 0
        height: over ? over.height : 0
    }

    // Its name above it, at the dock's top, kept on the screen: white,
    // bold, over a blurred black copy (createDockPointLabel, blurTitle).
    // 2.2.4 drew Prelude 16 pt and scaled that by 1.25; 16 pt's pixels on
    // the Pre3 are not known, 20 Pre3 px is the label's 40 px height less
    // its margins.
    Item {
        id: label
        objectName: "quickLaunchLabel"
        readonly property Item over: glow.over
        visible: !!over
        readonly property real centre: over ? over.x + over.width / 2 : 0
        width: title.implicitWidth + 12 * stache.s
        height: 40 * stache.s
        x: stache.clamp(centre - width / 2, 1, stache.width - width - 1)
        y: stache.dockTop

        Text {
            id: title
            anchors.centerIn: parent
            text: stache.highlight >= 0 ? (stache.items[stache.highlight].title || "") : ""
            color: "white"
            font.family: "Prelude"
            font.bold: true
            font.pixelSize: 20 * stache.s
            elide: Text.ElideRight
            width: Math.min(implicitWidth, stache.width - 24 * stache.s)
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: "black"
                shadowBlur: 0.3
                shadowHorizontalOffset: 0
                shadowVerticalOffset: 0
            }
        }
    }
}
