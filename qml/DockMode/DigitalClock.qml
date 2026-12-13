/* @@@LICENSE
*
*      Copyright (c) 2009-2013 LG Electronics, Inc.
*      Copyright (c) 2015-2016 Herman van Hazendonk <github.com@herrie.org>
*      Copyright (c) 2015-2016 Christophe Chapuis <chris.chapuis@gmail.com>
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
import WebOSCompositorBase 1.0

Item {
    id: digitalclock

    // The flip-tile PNGs are a fixed 150px wide, so the time row (four tiles
    // plus separators) is ~650px and the date row is wider still. On a narrow
    // dock (e.g. a 480px phone) that overflows the delegate and spills into the
    // neighbouring clocks. Shrink the whole face to fit the delegate width;
    // scale stays 1.0 on screens wide enough to hold it, so other devices are
    // unaffected.
    scale: lowPower ? 1.0 : Math.min(1.0, (width * 0.92) /
                    Math.max(1, timeRow.implicitWidth, dateRow.implicitWidth))
    transformOrigin: Item.Center

    //constants
    property int timeOffset: Units.gu(-0.4) 
    property int dateOffset: Units.gu(-0.4) 
    property int timeLandSize: Units.gu(15.8)
    property int timePortSize: Units.gu(12) 
    property int dateLandSize: Units.gu(5.2)
    property int datePortSize: Units.gu(3) 
    property bool timerRunning: false
    /*
     * The glance's face (GlanceView), drawn while the display is off: the
     * time alone in thin light-grey digits on black, without the flip tiles,
     * the date or a timer of its own - the glance sets hours and minutes.
     * False everywhere else, so exhibition mode's face is unchanged.
     */
    property bool lowPower: false
    // In the low-power face only: 1:05 PM rather than 13:05.
    property bool twelveHour: false

    function setHours() {
        var d = new Date
        return d.getHours(
                    ) //runtime.twelveHourClock ? (d.getHours() > 12 ? d.getHours()-12: d.getHours() == 0 ? 12 : d.getHours()) : d.getHours();
    }

    function setMinutes() {
        var d = new Date
        return d.getMinutes()
    }

    function setDate() {
        var d = new Date
        return d.getDate()
    }

    function setYear() {
        var d = new Date
        return d.getFullYear()
    }

    function setMonth() {
        var d = new Date
        var monthString = Qt.formatDate(d, "MMM")
        return monthString //runtime.getLocalizedMonth();
    }

    function setAMPM() {
        var d = new Date
        var ampmString = Qt.formatTime(d, "AP")
        return "AM" //runtime.getLocalizedAMPM();
    }

    property int hours: setHours()
    property int minutes: setMinutes()
    property int date: setDate()
    property int year: setYear()
    property string month: setMonth()
    property string ampm: setAMPM()
    property int isLandscape: (digitalclock.width
                               > digitalclock.height) ? 1 : 0 //(runtime.orientation+1)%2
    property variant orientation: ["portrait", "landscape"]

    function timeChanged() {
        var d = new Date
        hours = setHours()
        minutes = setMinutes()

        date = setDate()
        year = setYear()
        month = setMonth()
        ampm = setAMPM()
    }

    Timer {
        interval: 30*1000 // two refresh per minute
        running: digitalclock.timerRunning && !digitalclock.lowPower
        repeat: true
        onTriggered: digitalclock.timeChanged()
    }

    Row {
        id: timeRow
        visible: !digitalclock.lowPower
        spacing: 0
        anchors.centerIn: parent
        anchors.verticalCenterOffset: Units.gu(-4.8)
        Image {
            id: bgHour1
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-time.png"
        }
        Item {
            width: Units.gu(0.4)
            height: Units.gu(5.0)
        }
        Image {
            id: bgHour2
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-time.png"
        }
        Item {
            width: Units.gu(2.2)
            height: Units.gu(5.0)
        }
        Image {
            id: dots
            source: "../images/dockmode/time/digital/" + orientation[isLandscape] + "/dots.png"
        }
        Item {
            width: Units.gu(2.2)
            height: Units.gu(5.0)
        }
        Image {
            id: bgMin1
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-time.png"
        }
        Item {
            width: Units.gu(0.4)
            height: Units.gu(5.0)
        }
        Image {
            id: bgMin2
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-time.png"
        }
    }

    Row {
        id: dateRow
        visible: !digitalclock.lowPower
        spacing: 2
        anchors.centerIn: parent
        anchors.verticalCenterOffset: Units.gu(13.6)
        Image {
            id: bgMonth1
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
        Image {
            id: bgMonth2
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
        Image {
            id: bgMonth3
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
        Image {
            id: bgBlank1
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
        Image {
            id: bgDay1
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
        Image {
            id: bgDay2
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
        Image {
            id: bgBlank2
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
        Image {
            id: bgYear1
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
        Image {
            id: bgYear2
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
        Image {
            id: bgYear3
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
        Image {
            id: bgYear4
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date.png"
        }
    }

    Text {
        id: ampmText
        text: "" //runtime.twelveHourClock ? ampm : ""
        anchors.verticalCenterOffset: isLandscape === 1 ? Units.gu(
                                                              -9.5) : Units.gu(
                                                              -8.0)
        anchors.horizontalCenterOffset: isLandscape === 1 ? Units.gu(
                                                                -4.2) : Units.gu(
                                                                -3.8)
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? Units.gu(2.0) : Units.gu(1.5)
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgHour1
    }

    Text {
        id: hourTens
        text: parseInt(hours / 10)
        anchors.verticalCenterOffset: timeOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? timeLandSize : timePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgHour1
    }

    Text {
        id: hourOnes
        text: hours % 10
        anchors.verticalCenterOffset: timeOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? timeLandSize : timePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgHour2
    }

    Text {
        id: minuteTens
        text: parseInt(minutes / 10)
        anchors.verticalCenterOffset: timeOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? timeLandSize : timePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgMin1
    }
    Text {
        id: minuteOnes
        text: minutes % 10
        anchors.verticalCenterOffset: timeOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? timeLandSize : timePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgMin2
    }

    Text {
        id: monthFirst
        text: month.substring(0, 1).toUpperCase()
        anchors.verticalCenterOffset: dateOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? dateLandSize : datePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgMonth1
    }
    Text {
        id: monthSecond
        text: month.substring(1, 2).toUpperCase()
        anchors.verticalCenterOffset: dateOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? dateLandSize : datePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgMonth2
    }

    Text {
        id: monthThird
        text: month.substring(2, 3).toUpperCase()
        anchors.verticalCenterOffset: dateOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? dateLandSize : datePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgMonth3
    }

    Text {
        id: dayTens
        text: parseInt(date / 10)
        anchors.verticalCenterOffset: dateOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? dateLandSize : datePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgDay1
    }
    Text {
        id: dayOnes
        text: date % 10
        anchors.verticalCenterOffset: dateOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? dateLandSize : datePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgDay2
    }

    Text {
        id: yearThousands
        text: parseInt(year / 1000)
        anchors.verticalCenterOffset: dateOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? dateLandSize : datePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgYear1
    }
    Text {
        id: yearHundreads
        text: parseInt(year / 100) % 10
        anchors.verticalCenterOffset: dateOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? dateLandSize : datePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgYear2
    }

    Text {
        id: yearTens
        text: parseInt(year / 10) % 10
        anchors.verticalCenterOffset: dateOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? dateLandSize : datePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgYear3
    }
    Text {
        id: yearOnes
        text: year % 10
        anchors.verticalCenterOffset: dateOffset
        anchors.centerIn: parent
        font.family: "prelude"
        font.pixelSize: isLandscape === 1 ? dateLandSize : datePortSize
        color: "#e1e1e1"
        layer.mipmap: true
        parent: bgYear4
    }

    Row {
        visible: !digitalclock.lowPower
        spacing: 0
        anchors.centerIn: parent
        anchors.verticalCenterOffset: Units.gu(-4.8)
        Image {
            id: bgHour1Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-time-mask.png"
        }
        Item {
            width: Units.gu(0.4)
            height: Units.gu(5.0)
        }
        Image {
            id: bgHour2Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-time-mask.png"
        }
        Item {
            width: Units.gu(7.2)
            height: Units.gu(5.0)
        }
        Image {
            id: bgMin1Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-time-mask.png"
        }
        Item {
            width: Units.gu(0.4)
            height: Units.gu(5.0)
        }
        Image {
            id: bgMin2Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-time-mask.png"
        }
    }

    Row {
        visible: !digitalclock.lowPower
        spacing: Units.gu(0.2)
        anchors.centerIn: parent
        anchors.verticalCenterOffset: Units.gu(13.6) 
        Image {
            id: bgMonth1Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
        Image {
            id: bgMonth2Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
        Image {
            id: bgMonth3Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
        Image {
            id: bgBlank1Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
        Image {
            id: bgDay1Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
        Image {
            id: bgDay2Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
        Image {
            id: bgBlank2Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
        Image {
            id: bgYear1Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
        Image {
            id: bgYear2Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
        Image {
            id: bgYear3Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
        Image {
            id: bgYear4Mask
            source: "../images/dockmode/time/digital/"
                    + orientation[isLandscape] + "/flippers-date-mask.png"
        }
    }

    Row {
        id: lowPowerTime
        objectName: "lowPowerTime"
        visible: digitalclock.lowPower
        anchors.centerIn: parent
        spacing: Math.round(lowPowerDigits.font.pixelSize * 0.1)

        // "10:05", or "1:05" and "PM" with twelveHour
        readonly property string text: lowPowerDigits.text +
                                       (digitalclock.twelveHour ? " " + lowPowerAmPm.text : "")

        Text {
            id: lowPowerDigits
            text: (digitalclock.twelveHour ? ((digitalclock.hours + 11) % 12 + 1) : digitalclock.hours)
                  + ":" + (digitalclock.minutes < 10 ? "0" : "") + digitalclock.minutes
            font.family: "prelude"
            font.weight: Font.Light
            font.pixelSize: Math.round(Math.min(digitalclock.width * 0.24, digitalclock.height * 0.8))
            color: "#a0a0a0"
        }
        Text {
            id: lowPowerAmPm
            visible: digitalclock.twelveHour
            anchors.baseline: lowPowerDigits.baseline
            text: digitalclock.hours < 12 ? "AM" : "PM"
            font.family: "prelude"
            font.pixelSize: Math.round(lowPowerDigits.font.pixelSize * 0.3)
            color: "#808080"
        }
    }
}
