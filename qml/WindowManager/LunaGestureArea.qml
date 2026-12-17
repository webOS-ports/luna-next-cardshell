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

import QtQuick 2.0
import LunaNext.Shell 0.1

import "../Utils"

Item {
    id: gestureAreaItem
    property bool enableGestureArea: true

    signal tapGesture
    signal pressAndHoldGesture(real x, real y)
    signal swipeUpGesture(int modifiers)
    signal swipeDownGesture(int modifiers)
    signal swipeLeftGesture(int modifiers)
    signal swipeRightGesture(int modifiers)

    //! Asked first on a back gesture: a function that returns true when it
    //! used the gesture up, to close the system menu. The card and the
    //! launcher then do not hear of it.
    property var backInterceptor: null

    //! The back gesture, or a key that stands in for it
    function back(modifiers) {
        if (backInterceptor && backInterceptor())
            return;
        swipeLeftGesture(modifiers);
    }

    //! Quick launch: a swipe up, held still above the area (see SwipeArea).
    //! Positions are the scene's: the finger has left the area by then.
    property alias quickLaunchEnabled: gestureAreaInput.quickLaunchEnabled
    readonly property alias quickLaunching: gestureAreaInput.quickLaunching
    signal quickLaunchStarted(real sceneX, real sceneY)
    signal quickLaunchMoved(real sceneX, real sceneY)
    signal quickLaunchEnded(real sceneX, real sceneY)
    signal quickLaunchCanceled()

    focus: true

    // Black rectangle behind, and a glowing image in front
    Rectangle {
        anchors.fill: parent
        color: "black"
    }
    Image {
        id: glowImage
        anchors.centerIn: parent
        height: parent.height*0.5
        width: parent.width*0.7
        source: "../images/glow.png"
        layer.mipmap: true
        fillMode: Image.PreserveAspectFit
    }
    Image {
        id: glowImageMask
        visible: false
        y: glowImage.y
        height: glowImage.height
        width: glowImage.width
        source: "../images/glowMask.png"
        layer.mipmap: true
        fillMode: Image.Stretch
    }

    SequentialAnimation {
        id: glowRightToLeft
        PropertyAction { target: glowImageMask; property: "x"; value: glowImage.x + glowImage.width }
        PropertyAction { target: glowImageMask; property: "visible"; value: true }
        NumberAnimation { target: glowImageMask; property: "x"; to: glowImage.x - glowImage.width; duration: 500 }
        PropertyAction { target: glowImageMask; property: "visible"; value: false }
    }
    SequentialAnimation {
        id: glowLeftToRight
        PropertyAction { target: glowImageMask; property: "x"; value: glowImage.x - glowImage.width }
        PropertyAction { target: glowImageMask; property: "visible"; value: true }
        NumberAnimation { target: glowImageMask; property: "x"; to: glowImage.x + glowImage.width; duration: 500 }
        PropertyAction { target: glowImageMask; property: "visible"; value: false }
    }

    SwipeArea {
        id: gestureAreaInput
        anchors.fill: parent

        onSwipeRightGesture: (modifiers) => {
            glowLeftToRight.start();
            gestureAreaItem.swipeRightGesture(modifiers);
        }
        onSwipeLeftGesture: (modifiers) => {
            glowRightToLeft.start();
            gestureAreaItem.back(modifiers);
        }
        onSwipeUpGesture: (modifiers) => { gestureAreaItem.swipeUpGesture(modifiers); }
        onSwipeDownGesture: (modifiers) =>  { gestureAreaItem.swipeDownGesture(modifiers); }

        onTapped: gestureAreaItem.tapGesture();
        onQuickLaunchStarted: (sceneX, sceneY) => gestureAreaItem.quickLaunchStarted(sceneX, sceneY)
        onQuickLaunchMoved: (sceneX, sceneY) => gestureAreaItem.quickLaunchMoved(sceneX, sceneY)
        onQuickLaunchEnded: (sceneX, sceneY) => gestureAreaItem.quickLaunchEnded(sceneX, sceneY)
        onQuickLaunchCanceled: gestureAreaItem.quickLaunchCanceled()
        onPressAndHoldGesture: (x, y) => gestureAreaItem.pressAndHoldGesture(x, y);
    }
}
