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
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>
 */

import QtQuick 2.0
import LunaNext.Common 0.1
import LuneOS.Components 1.0

/*
 * "SIM card removed": on a device whose modem only looks for a card when it
 * starts, a SIM put in now is not seen until the next restart. Shown by
 * SimRestartPromptArea; this is only the dialog.
 *
 * ask(label) shows it, label naming the slot on a dual-SIM device ("" on
 * one with a single slot). answered(true) is Restart, answered(false) is
 * Later. Restart takes a tap only armDelayMs after the dialog is shown, so
 * a tap meant for what was under it does not restart the phone.
 */
Dialog {
    id: prompt

    property int armDelayMs: 1000
    readonly property bool armed: _armed
    readonly property bool asking: _asking

    signal answered(bool restart)

    property bool _armed: false
    property bool _asking: false
    property string _label: ""

    readonly property real _buttonWidth: Units.gu(26.0)
    property real _buttonGap: Units.gu(1.5)

    title: "SIM card removed"
    titlePixelSize: FontUtils.sizeToPixels("large")
    message: (_label !== "" ? _label + " was taken out. " : "")
             + "This phone only finds a SIM card when it starts. Restart it to use a new one."
    messagePixelSize: FontUtils.sizeToPixels("medium")
    dialogWidth: Math.min(Units.gu(36), parent ? parent.width - Units.gu(2) : Units.gu(36))
    dialogHeight: fittedHeight
    visible: false

    function ask(label) {
        _label = label || "";
        _asking = true;
        _armed = false;
        arming.restart();
        open();
    }

    function withdraw() {
        arming.stop();
        _armed = false;
        _asking = false;
        if (opened)
            close();
    }

    function _answer(restart) {
        if (!_asking || (restart && !_armed))
            return;
        withdraw();
        answered(restart);
    }

    property Timer _arming: Timer {
        id: arming
        interval: prompt.armDelayMs
        onTriggered: prompt._armed = true
    }

    Item {
        width: 1
        height: Math.max(0, prompt._buttonGap - 2 * parent.spacing)
    }
    DialogButton {
        objectName: "simRestartNow"
        text: "Restart"
        enabled: prompt.armed
        opacity: enabled ? 1 : 0.4
        color: "#2aa100"
        fontcolor: "white"
        buttonWidth: prompt._buttonWidth
        anchors.horizontalCenter: parent.horizontalCenter
        onClicked: prompt._answer(true)
    }
    Item {
        width: 1
        height: Math.max(0, prompt._buttonGap - 2 * parent.spacing)
    }
    DialogButton {
        objectName: "simRestartLater"
        text: "Later"
        color: "white"
        fontcolor: "#292929"
        buttonWidth: prompt._buttonWidth
        anchors.horizontalCenter: parent.horizontalCenter
        onClicked: prompt._answer(false)
    }
}
