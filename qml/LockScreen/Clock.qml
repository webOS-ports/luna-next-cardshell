/*
 * Copyright (C) 2016 Herman van Hazendonk <github.com@herrie.org>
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

import QtQuick 2.6
import LunaNext.Common 0.1
import LuneOS.System 1.0
import QtQml 2.2

Item {
    id: clockItem
    anchors.fill: parent
    property string timeFormat: "HH12"
    property string localeLanguage: "en"
    property string localeCountry: "en"
    property alias firstImageUrl: firstImage.source
    property alias secondImageUrl: secondImage.source
    property string timeSeparator: ""
    property alias thirdImageUrl: thirdImage.source
    property alias fourthImageUrl: fourthImage.source
    property alias fifthImageUrl: fifthImage.source
    property string screenLockImagePrefix: "../images/lockscreen/screen-lock-clock-"
    property string screenLockImageSuffix: ".png"
    // Leading digit of the current time, kept up to date by timeChanged().
    // The first image's visibility must follow this property: a binding on
    // new Date() is evaluated once and never again, so a shell started at
    // 09:xx kept hiding the digit and showed 15:xx as "5:xx".
    property string firstDigit: ""

    // Where the digits end: the lock screen's list of notifications stays
    // below them.
    readonly property real digitsBottom: clockDigits.y + clockDigits.height

    function onPrefsChanged(response) {
        if (response.timeFormat !== undefined) {
            timeFormat = response.timeFormat
        }

        // Not every update carries the locale
        if (response.locale && response.locale.countryCode !== undefined) {
            localeCountry = response.locale.countryCode.toUpperCase()
        }
        if (response.locale && response.locale.languageCode !== undefined) {
            localeLanguage = response.locale.languageCode
        }
    }

    function onPrefsError(message) {
        console.log("Failed to call timeFormat service: " + message)
    }

    function timeChanged() {
        var now = Qt.formatTime(new Date(), timeFormat === "HH24" ? "hh:mm" : "hh:mm AP")
        firstDigit = now.substring(0,1)
        firstImageUrl = screenLockImagePrefix.concat(firstDigit).concat(screenLockImageSuffix)
        secondImageUrl = screenLockImagePrefix.concat(now.substring(1,2)).concat(screenLockImageSuffix)

        var locale = Qt.locale(localeLanguage+"_"+localeCountry)
        if(locale.timeFormat().toUpperCase().indexOf("H.M")!==-1) {
            timeSeparator = "decimal"
        } else {
            timeSeparator = "colon"
        }

        thirdImageUrl = screenLockImagePrefix.concat(timeSeparator).concat(screenLockImageSuffix)
        fourthImageUrl = screenLockImagePrefix.concat(now.substring(3,4)).concat(screenLockImageSuffix)
        fifthImageUrl = screenLockImagePrefix.concat(now.substring(4,5)).concat(screenLockImageSuffix)
    }

    /*
     * Whether the clock has to keep up with the time: while nobody can see it
     * there is nothing to update, and a timer that keeps firing only wakes
     * the CPU for no reason. The lock screen clears this while the display is
     * off. When it comes back the digits are brought up to date at once, so
     * they are right the moment the screen lights up, after a suspend too.
     */
    property bool ticking: visible

    onTickingChanged: refresh()
    onTimeFormatChanged: timeChanged()
    onLocaleLanguageChanged: timeChanged()
    onLocaleCountryChanged: timeChanged()
    Component.onCompleted: refresh()

    // Milliseconds until the next minute begins, plus a little so the timer
    // never fires just before the minute changes and shows the old one.
    function msToNextMinute() {
        var now = new Date();
        return 60000 - (now.getSeconds() * 1000 + now.getMilliseconds()) + 50;
    }

    function refresh() {
        if (!ticking) {
            minuteTimer.stop();
            return;
        }
        timeChanged();
        minuteTimer.interval = msToNextMinute();
        minuteTimer.restart();
    }

    // Fires once, just after the minute changes, instead of every second. It
    // counts on a clock that stops while the device is suspended, which is
    // why it is not left running then: refresh() starts it over from the
    // wall-clock time when the clock is seen again.
    Timer {
        id: minuteTimer
        repeat: false
        onTriggered: clockItem.refresh()
    }
    property alias _minuteTimer: minuteTimer  // for the tests


    SystemPreferences {
        clientName: "com.webos.surfacemanager.cardshell"
        keys: ["timeFormat", "locale"]
        onUpdated: (response) => clockItem.onPrefsChanged(response)
        onError: (message) => clockItem.onPrefsError(message)
    }

    Row {
        id: clockDigits
        height: Units.gu(8)
        // Not drawn while they stand still: the first frame as the screen
        // comes on can be drawn before the shell hears that it is on, and
        // showed the time it went off at.
        opacity: clockItem.ticking ? 1 : 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        // Clamp: on short landscape screens (e.g. 480px tall) 35% of the
        // height is less than two clock heights, and a negative margin would
        // push the digits up over the status bar. Keep at least gu(2) of
        // breathing room below the bar.
        anchors.topMargin: Math.max(Units.gu(2), (parent.height * 0.35) - (clockDigits.height * 2))
        children: [
        Image {
            id: firstImage
            source: firstImageUrl
            visible: firstDigit !== "0"
            height: parent.height
            fillMode: Image.PreserveAspectFit
            mipmap: true
        },

        Image {
            id: secondImage
            source: secondImageUrl
            height: parent.height
            fillMode: Image.PreserveAspectFit
            mipmap: true
        },

        Image {
            id: thirdImage
            source: "../images/lockscreen/screen-lock-clock-colon.png" //thirdImageUrl
            height: parent.height
            fillMode: Image.PreserveAspectFit
            mipmap: true
        },

        Image {
            id: fourthImage
            source: fourthImageUrl
            height: parent.height
            fillMode: Image.PreserveAspectFit
            mipmap: true
        },

        Image {
            id: fifthImage
            source: fifthImageUrl
            height: parent.height
            fillMode: Image.PreserveAspectFit
            mipmap: true
        }]
    }
}
