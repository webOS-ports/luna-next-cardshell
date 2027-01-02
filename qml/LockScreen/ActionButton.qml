/* @@@LICENSE
*
*      Copyright (c) 2009-2013 LG Electronics, Inc.
*      Copyright (c) 2026 Herman van Hazendonk <github.com@herrie.org>
*
* Licensed under the Apache License, Version 2.0 (the "License");
* you may not use this file except in compliance with the License.
* You may obtain a copy of the License at
*
* http://www.apache.org/licenses/LICENSE-2.0
*
* Unless required by applicable law or agreed to in writing, software
* distributed under the License is distributed on an "AS IS" BASIS,
* WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
* See the License for the specific language governing permissions and
* limitations under the License.
*
* LICENSE@@@ */

import QtQuick 2.0
import LunaNext.Common 0.1

import "../Utils" as Utils

/*
 * The button of the lock pads and of MessageDialog: webOS's ActionButton.qml,
 * with its art redrawn at four times the size. The art has 4 of webOS's pixels
 * of empty room above and below, so a row of buttons needs no spacing around it.
 */
Item {
    id: actionButton

    property string caption: "Button"
    property bool   active: true
    property bool   affirmative: false
    // webOS named a red image for this but had none: drawn as a neutral button
    property bool   negative: false
    property real   inactiveOpacity: 0.70

    readonly property bool isPressed: active && mouseArea.pressed && mouseArea.containsMouse

    signal action()

    width:  Utils.WebOSPx.px(200)
    height: Utils.WebOSPx.px(40)

    Utils.ArtBorderImage {
        anchors.fill: parent
        source: Qt.resolvedUrl("../images/pin/button-"
                               + (actionButton.affirmative ? "green" : "black")
                               + (actionButton.isPressed ? "-press" : "") + ".png")
        density: 4
        border { left: 40; top: 40; right: 40; bottom: 40 }
        opacity: actionButton.active ? 1.0 : actionButton.inactiveOpacity
    }

    Text {
        anchors.centerIn: parent
        text: actionButton.caption
        color: "#FFF"
        font.family: "Prelude"
        font.bold: true
        font.pixelSize: FontUtils.sizeToPixels("13pt") // webOS: 16
        opacity: actionButton.active ? 1.0 : actionButton.inactiveOpacity
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        onClicked: {
            if (actionButton.active)
                actionButton.action();
        }
    }
}
