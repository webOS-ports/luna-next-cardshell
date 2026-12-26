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
import WebOSCompositorBase 1.0

Item {
    id: justTypeFieldItem
    property Item windowManagerInstance

    // an invisible item doesn't receive mouse/touch events, so the field
    // can't be triggered while it is hidden behind a maximized window
    visible: opacity > 0

    /*!
     * \brief Ask for Just Type, and say which key asked for it.
     *
     * \a pressedKey is the key that triggered this, or 0 when the field was
     * tapped instead. It has to travel with the signal: this key is consumed
     * here, where the launcher window does not have the focus yet to receive
     * it, so whoever brings that window up has to hand it over afterwards.
     */
    signal showJustType(int pressedKey, int modifiers)

    /*
     * The field is webOS 3's search pill (LunaCE OverlayWindowManager), on a
     * phone as well, as Lunacy drew it there (Docs/phone.md):
     * its 90x50 background stretched between 40 px end caps, the search icon
     * 15 px in from the right, and "Just type..." in Prelude 18 oblique at 80%
     * white, 20 px in from the left and 45 px clear of the right edge.
     */
    readonly property bool webOSTabletLayout: Settings.tabletUi
    function tpx(v) { return Units.gu(v / 10); }

    // The art's caps are 40 TouchPad pixels: drawn at that scale, or they
    // would shrink on a screen denser than the TouchPad's
    BorderImage {
        readonly property real unit: justTypeFieldItem.tpx(1)
        transformOrigin: Item.TopLeft
        scale: unit
        width: parent.width / unit
        height: parent.height / unit
        smooth: true
        border { left: 40; right: 40 }
        source: "../images/launcher/search-field-bg-launcher.png"
    }
    Image {
        anchors { right: parent.right; rightMargin: justTypeFieldItem.tpx(15); verticalCenter: parent.verticalCenter }
        width: justTypeFieldItem.tpx(32); height: width
        sourceSize: Qt.size(width, height)
        source: "../images/launcher/search-button-launcher.png"
    }
    Text {
        anchors { fill: parent; leftMargin: justTypeFieldItem.tpx(20); rightMargin: justTypeFieldItem.tpx(45) }
        anchors.topMargin: -justTypeFieldItem.tpx(1)
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        font.family: "Prelude"
        font.italic: true
        font.pixelSize: justTypeFieldItem.tpx(18)
        text: "Just type..."
        color: "white"
        opacity: 0.8
    }

    MouseArea {
        anchors.fill: parent
        enabled: justTypeFieldItem.state === "visible"
        onClicked: justTypeFieldItem.showJustType(0, 0)
    }

    Keys.onPressed: (event) => {
        if(visible && opacity>0 && __isDisplayableKey(event.key) ) {
                        showJustType(event.key, event.modifiers);
                        event.accepted = true;
        }
    }

    states: [
        State {
            name: "hidden"
            PropertyChanges { target: justTypeFieldItem; opacity: 0 }
        },
        State {
            name: "visible"
            PropertyChanges { target: justTypeFieldItem; opacity: 1 }
        }
    ]

    // webOS faded it in 200 ms OutCubic (OverlayWindowManager)
    transitions: Transition { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    Connections {
        target: windowManagerInstance
        function onSwitchToLockscreen() {
            state = "hidden";
        }
        function onSwitchToDockMode() {
            state = "hidden";
        }
        function onSwitchToMaximize(window) {
            state = "hidden";
        }
        function onSwitchToFullscreen(window) {
            state = "hidden";
        }
        function onSwitchToCardView() {
            state = "visible";
        }
        function onSwitchToLauncherView() {
            state = "hidden";
        }
    }

    Component.onCompleted: state = "visible"

    function __isDisplayableKey(key)
    {
        /*
         * In QtQuick the keycode that can be actually displayed have a value
         * between 0x00 and 0xff.
        */

        if( key <= 0x0ff && key >=0x02)
            return true;
        return false;
    }
}
