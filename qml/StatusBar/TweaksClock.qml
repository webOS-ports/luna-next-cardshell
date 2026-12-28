/*
 * Copyright (C) 2017 Christophe Chapuis <chris.chapuis@gmail.com>
 * Copyright (C) 2017 Herman van Hazendonk <github.com@herrie.org>
 * Copyright (C) 2017 Nikolay Nizov <nizovn@gmail.com>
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
import LuneOS.System 1.0
import LunaNext.Common 0.1

import "../AppTweaks"

Item {
    id: title
    /*
     * webOS's tablet clock is as wide as "00:00" plus its padding either
     * side, whatever the time (LunaCE StatusBarClock): the icons beside it
     * do not shuffle when 9:59 turns 10:00. 0 keeps the text's own width,
     * and so does a reading with the date in it.
     */
    property real textPadding: -1
    TextMetrics {
        id: sampleMetrics
        font: titleText.font
        text: "00:00"
    }
    implicitWidth: textPadding >= 0 && AppTweaks.dateTimeTweakValue === "timeOnly"
                   ? Math.max(titleText.contentWidth, Math.round(sampleMetrics.advanceWidth)) + 2 * textPadding
                   : titleText.contentWidth
    property string timeFormat: "HH24"
    property real fontSize: FontUtils.sizeToPixels("medium")
    //! Moves the text down (or up, negative) from the middle of the item
    property real textOffsetY: 0
    signal triggered

    /*
     * Whether the clock has to keep up with the time. The status bar clears
     * this while the display is off: a timer firing then only wakes the CPU.
     * When it is set again the text is brought up to date at once, after a
     * suspend too. The lock screen's date follows triggered(), so this stays
     * set there even though the clock itself is hidden.
     */
    property bool ticking: true

    onTickingChanged: refresh()
    onTimeFormatChanged: titleText.updateClock()
    Component.onCompleted: refresh()

    Connections {
        target: AppTweaks
        function onDateTimeTweakValueChanged() { titleText.updateClock(); }
    }

    // Milliseconds until the next minute begins, plus a little so the timer
    // never fires just before the minute changes and shows the old one.
    function msToNextMinute() {
        var now = new Date();
        return 60000 - (now.getSeconds() * 1000 + now.getMilliseconds()) + 50;
    }

    function refresh() {
        titleText.updateClock();
        title.triggered();
        if (ticking) {
            clockTimer.interval = msToNextMinute();
            clockTimer.restart();
        } else {
            clockTimer.stop();
        }
    }

    function handleTimeFormat(response) {
        if (response.timeFormat !== undefined)
            timeFormat = response.timeFormat
    }

    function onTimeFormatError(message) {
        console.log("Failed to call timeFormat service: " + message)
    }

    SystemPreferences {
        clientName: "com.webos.surfacemanager.cardshell"
        keys: ["timeFormat"]
        onUpdated: (response) => title.handleTimeFormat(response)
        onError: (message) => title.onTimeFormatError(message)
    }

    Text {
        id: titleText
        // Fixed width (textPadding) centres the reading in a box wider than
        // it, which would put it on half a pixel as often as not; place it
        // on whole ones instead.
        anchors.fill: title.textPadding >= 0 ? undefined : parent
        anchors.topMargin: title.textOffsetY
        anchors.bottomMargin: -title.textOffsetY
        x: title.textPadding >= 0 ? Math.round((title.width - contentWidth) / 2) : 0
        y: title.textPadding >= 0 ? (title.height - contentHeight) / 2 + title.textOffsetY : 0
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        color: "white"
        font.family: Settings.fontStatusBar
        font.pixelSize: title.fontSize
        font.bold: true

        // Fires once, just after the minute changes: the clock shows no
        // seconds. It counts on a clock that stops while the device is
        // suspended, so it is not left running then; refresh() starts it
        // over from the wall-clock time.
        Timer {
            id: clockTimer
            repeat: false
            onTriggered: title.refresh()
        }

        function updateClock() {
            if (AppTweaks.dateTimeTweakValue === "dateTime")
                titleText.text = timeFormat === "HH24" ? Qt.formatDateTime(new Date(),
                                                   "dd-MMM-yyyy h:mm") : Qt.formatDateTime(new Date(),
                                                   "dd-MMM-yyyy h:mm AP")
            else if (AppTweaks.dateTimeTweakValue === "timeOnly")
                titleText.text = timeFormat === "HH24" ? Qt.formatTime(new Date(), "h:mm") : Qt.formatTime(new Date(), "h:mm AP")
            else if (AppTweaks.dateTimeTweakValue === "dateOnly")
                titleText.text = Qt.formatDate(new Date(),
                                                   "dd-MMM-yyyy")
            else  // no Tweaks option set yet: the time
                titleText.text = timeFormat === "HH24" ? Qt.formatTime(new Date(), "h:mm") : Qt.formatTime(new Date(), "h:mm AP")
        }
    }
    property alias _clockTimer: clockTimer  // for the tests
}
