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

pragma ComponentBehavior: Bound

import QtQuick 2.0
import QtQml 2.2
import LunaNext.Common 0.1
import WebOSCompositorBase 1.0

Item {
    id: analogclock

    property int glass: 1
    property variant type: ["matte","glass"]
    property bool timerRunning: false
    /*
     * The glance's face (GlanceView), drawn while the display is off: thin
     * light-grey hour and minute hands and hour marks on black, no images,
     * no seconds hand, no date, no animation, and no timer of its own - the
     * glance sets hours and minutes. False everywhere else, so exhibition
     * mode's faces are unchanged.
     */
    property bool lowPower: false
    // The user's locale ("en_us"), for the glass face's long date. Qt 6 has
    // no Qt.DefaultLocaleLongDate any more, and the shell runs with LANG=C,
    // so the long date has to be asked of the locale the user chose.
    property string localeName: typeof preferences !== "undefined" && preferences ? preferences.locale : ""
    onLocaleNameChanged: day = getDay()

    function getHours() {
        var date = new Date
        return date.getHours()
    }

    function getMinutes(){
        var date = new Date
        return date.getMinutes()
    }

    function getSeconds(){
        var date = new Date
        return date.getSeconds()
    }

    function getDay(){
        var date = new Date 
        var dateString=glass ? Qt.formatDate(date, Qt.locale(localeName), Locale.LongFormat) : date.getDate();
        return dateString;
    }

    function getWeekDay(){
        var date = new Date
        var days = ['Sun','Mon','Tue','Wed','Thu','Fri','Sat']
        return days[ date.getDay() ]
        //return runtime.getLocalizedDay();
    }

    property int hours: getHours()
    property int minutes: getMinutes()
    property int seconds: getSeconds()
    property int milliseconds
    property int secondAdjustment
    property string day:getDay()
    property string weekday:getWeekDay()

    function timeChanged() {
        var date = new Date;
        hours = getHours();
        minutes = getMinutes();
        seconds = getSeconds();
        day = getDay();
        weekday = getWeekDay();
    }

    Timer {
        interval: glass ? 30*1000 : 1000
        running: analogclock.timerRunning && !analogclock.lowPower;
        repeat: true;
        onTriggered: analogclock.timeChanged()
    }

     Image {
         id: face
         // Everything below but the low-power face hangs from this image.
         visible: !analogclock.lowPower
         source: "../images/dockmode/time/analog/"+type[glass]+"/base.png"
         anchors.centerIn: parent
         width: (analogclock.width > analogclock.height) ? analogclock.height * 0.75 : analogclock.width * 0.75
         height: (analogclock.height > analogclock.width) ? analogclock.width * 0.75 : analogclock.height * 0.75
     }

     Text {
         id: dayText
         text: day
         parent: face
         anchors.centerIn: parent
         anchors.horizontalCenterOffset: glass ? 0 : (analogclock.height > analogclock.width) ? Units.gu(7) : Units.gu(10.8) 
         anchors.verticalCenterOffset: glass ? (analogclock.height > analogclock.width) ? Units.gu(20) : Units.gu(30) : Units.gu(0) 
         font.family: "prelude"
         font.pixelSize: (analogclock.height > analogclock.width) ? Units.gu(3) : Units.gu(4) 
         color: "#e1e1e1"
     }

     Text {
         id: dayofWeekText
         text: weekday
         visible: !glass
         parent: face
         anchors.centerIn: parent
         anchors.horizontalCenterOffset: (analogclock.height > analogclock.width) ? Units.gu(-6.5) : Units.gu(-10.8) 
         anchors.verticalCenterOffset: Units.gu(0)
         font.family: "prelude"
         font.pixelSize: (analogclock.height > analogclock.width) ? Units.gu(3) : Units.gu(4)
         color: "#e1e1e1"
     }

     Image {
         id: hourHand
         // Hands are a full 508px canvas (pivot centred); the face is scaled to
         // width*0.75, so scale each hand by the same factor or it overshoots the
         // dial on a small screen. sourceSize is the natural 508px.
         scale: face.width / face.sourceSize.width
         source: "../images/dockmode/time/analog/"+type[glass]+"/hour.png"
         anchors.centerIn: parent
         parent: face
         layer.mipmap: true
         transform: Rotation {
             id: hourRotation
             origin.x: hourHand.width/2; origin.y: hourHand.height/2;
             angle: (analogclock.hours * 30) + (analogclock.minutes * 0.5)
             Behavior on angle {
                 RotationAnimation{ direction: RotationAnimation.Clockwise }
             }
         }
     }

     Image {
         id: minuteHand
         // Hands are a full 508px canvas (pivot centred); the face is scaled to
         // width*0.75, so scale each hand by the same factor or it overshoots the
         // dial on a small screen. sourceSize is the natural 508px.
         scale: face.width / face.sourceSize.width
         source: "../images/dockmode/time/analog/"+type[glass]+"/minute.png"
         anchors.centerIn: parent
         parent: face
         layer.mipmap: true
         transform: Rotation {
             id: minuteRotation
             origin.x: minuteHand.width/2; origin.y: minuteHand.height/2;
             angle: analogclock.minutes * 6
             Behavior on angle {
                 RotationAnimation{ direction: RotationAnimation.Clockwise }
             }
         }

     }

     Image {
         id: secondHand
         objectName: "secondHand"
         // Hands are a full 508px canvas (pivot centred); the face is scaled to
         // width*0.75, so scale each hand by the same factor or it overshoots the
         // dial on a small screen. sourceSize is the natural 508px.
         scale: face.width / face.sourceSize.width
         source: glass ? "" : "../images/dockmode/time/analog/"+type[glass]+"/second.png"
         anchors.centerIn: parent
         parent: face
         layer.mipmap: true
         transform: Rotation {
             id: secondRotation
             origin.x: secondHand.width/2; origin.y: secondHand.height/2;
             angle: analogclock.seconds * 6
             Behavior on angle {
                 RotationAnimation{ direction: RotationAnimation.Clockwise; easing.type: Easing.OutBack; duration: 300 }
             }
         }
     }

     Item {
         id: lowPowerFace
         objectName: "lowPowerFace"
         visible: analogclock.lowPower
         anchors.centerIn: parent
         width: Math.min(analogclock.width, analogclock.height) * 0.75
         height: width

         readonly property real radius: width / 2
         readonly property real stroke: Math.max(2, Math.round(width / 120))

         Repeater {
             model: 12
             Rectangle {
                 // A mark per hour, a little longer at 12, 3, 6 and 9.
                 id: tick
                 required property int index
                 width: lowPowerFace.stroke
                 height: lowPowerFace.radius * (tick.index % 3 === 0 ? 0.12 : 0.06)
                 x: lowPowerFace.radius - width / 2
                 y: 0
                 color: "#707070"
                 antialiasing: true
                 transform: Rotation {
                     origin.x: lowPowerFace.stroke / 2
                     origin.y: lowPowerFace.radius
                     angle: tick.index * 30
                 }
             }
         }

         Rectangle {
             id: lowPowerHourHand
             objectName: "lowPowerHourHand"
             width: lowPowerFace.stroke * 2
             height: lowPowerFace.radius * 0.5
             x: lowPowerFace.radius - width / 2
             y: lowPowerFace.radius - height
             radius: width / 2
             color: "#a0a0a0"
             antialiasing: true
             transform: Rotation {
                 origin.x: lowPowerHourHand.width / 2
                 origin.y: lowPowerHourHand.height
                 angle: (analogclock.hours % 12) * 30 + analogclock.minutes * 0.5
             }
         }

         Rectangle {
             id: lowPowerMinuteHand
             objectName: "lowPowerMinuteHand"
             width: lowPowerFace.stroke
             height: lowPowerFace.radius * 0.8
             x: lowPowerFace.radius - width / 2
             y: lowPowerFace.radius - height
             radius: width / 2
             color: "#a0a0a0"
             antialiasing: true
             transform: Rotation {
                 origin.x: lowPowerMinuteHand.width / 2
                 origin.y: lowPowerMinuteHand.height
                 angle: analogclock.minutes * 6
             }
         }
     }
 }
