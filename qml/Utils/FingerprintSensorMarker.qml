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

import QtQuick 2.6
import QtQuick.Window 2.2
import LuneOS.Service 1.0
import LuneOS.System 1.0

/*
 * Marks where an under-display fingerprint sensor is, while the sensor is
 * waiting for a finger: during an enrolment (Settings) and an identify (the
 * lockscreen, or an app). Android's SystemUI draws the same; without it the
 * owner sees a patch of panel light up only once they have already found
 * the spot.
 *
 * webos-fingerprint-adapter's getStatus carries the sensor's centre and
 * radius in display pixels, in the panel's natural orientation. So this sits
 * outside the OrientationHelper, in the view root, whose coordinates are the
 * panel's (divided by the device pixel ratio). It takes no input: the touch
 * goes on to the window below, and biomd reads the touchscreen itself.
 */
Item {
    id: marker

    // from getStatus; radius 0 while there is no under-display sensor
    property string sensorType: ""
    property real sensorX: 0
    property real sensorY: 0
    property real sensorRadius: 0
    property string fpState: "FPSTATE_UNKNOWN"

    readonly property bool waitingForFinger: sensorRadius > 0 &&
        (fpState === "FPSTATE_ENROLLING" || fpState === "FPSTATE_IDENTIFYING")

    // set while something must not be covered, such as the lockscreen's
    // PIN pad, whose keys are where the sensor is; it hides the marker at
    // once, without the fade
    property bool hidden: false

    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1

    enabled: false      // never takes a touch
    visible: opacity > 0 && !hidden
    opacity: waitingForFinger ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 150 } }

    Item {
        id: spot
        width: 2 * marker.sensorRadius / marker.dpr
        height: width
        x: marker.sensorX / marker.dpr - width / 2
        y: marker.sensorY / marker.dpr - height / 2

        // a steady ring around the sensor
        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: width
            radius: width / 2
            color: Qt.rgba(1, 1, 1, 0.08)
            border.color: Qt.rgba(1, 1, 1, 0.85)
            border.width: Math.max(2, width / 40)
        }

        // a fingerprint inside the ring
        Image {
            anchors.centerIn: parent
            width: parent.width * 0.62
            height: width
            source: "../images/fingerprint-sensor.svg"
            sourceSize.width: width
            sourceSize.height: height
            smooth: true
        }
    }

    LunaService {
        id: service
        name: "com.webos.surfacemanager.cardshell"

        function handleStatus(message) {
            var response = JSON.parse(message.payload);
            if (response.returnValue === false)
                return;
            marker.fpState = response.state || "FPSTATE_UNKNOWN";
            var s = response.sensor;
            if (s && s.radius > 0) {
                marker.sensorType = s.type;
                marker.sensorX = s.x;
                marker.sensorY = s.y;
                marker.sensorRadius = s.radius;
            } else {
                marker.sensorRadius = 0;
            }
        }

        function handleError(message) {
            marker.fpState = "FPSTATE_UNKNOWN";
        }
    }

    // webos-fingerprint-adapter exists only where there is a sensor, and a
    // plain subscription dies with it when it restarts: (re)subscribe each
    // time it appears
    ServiceStatus {
        serviceName: "com.webos.service.fingerprint"
        clientName: "com.webos.surfacemanager.cardshell"
        onAvailableChanged: {
            if (available)
                service.subscribe("luna://com.webos.service.fingerprint/getStatus",
                                  "{\"subscribe\":true}", service.handleStatus, service.handleError);
            else
                marker.fpState = "FPSTATE_UNKNOWN";
        }
    }
}
