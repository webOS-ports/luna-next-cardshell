/*
 * Glance screen and double tap to wake.
 *
 * For devices whose display backend keeps the panel, its link and the scene
 * graph up while the display is "off" and only takes the brightness to zero,
 * and whose touch controller stays on: OLED phones such as the Lumia 950.
 * A device declares that with the glanceScreenAvailable systemservice
 * preference, set by its own machine service (on the Lumia 950 talkman-glance
 * in meta-microsoft, which also holds the panel at a low brightness while the
 * glance clock is up). Everywhere else this item never shows.
 *
 * With the display off it covers the whole shell in black, the lock screen
 * included, and:
 *  - with glanceScreen on, shows a dim clock, date and battery level. On an
 *    OLED panel the black around it costs nothing. The clock moves a little
 *    every minute so no pixel stays lit in one place.
 *  - with tapToWake on, turns the display on at a double tap.
 *
 * It stays out of the way during a call: there the display goes off because
 * the phone is at the ear (proximity), and a cheek must not wake it.
 *
 * Settings > Display sets glanceScreen and tapToWake, and shows them only
 * where glanceScreenAvailable is true.
 */
import QtQuick.Window 2.15
import QtQuick 2.0
import LuneOS.Service 1.0
import "../Connectors"

Item {
    id: glance

    property bool inCall: false

    property bool displayOn: true
    property bool glanceEnabled: false
    property bool tapToWake: false
    property bool available: false

    readonly property bool active: available && !displayOn && !inCall && (glanceEnabled || tapToWake)

    anchors.fill: parent
    visible: active

    onActiveChanged: if (active) refresh(); else minuteTimer.stop()
    onGlanceEnabledChanged: if (active) refresh()

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    // Swallows every touch while up; a double tap wakes when that is on.
    /* Own double-tap detection: Qt's doubleClicked only accepts a second tap within
       startDragDistance (~10 px), well under a millimetre on this 565 ppi panel, so most
       real double taps were rejected. Two presses within 450 ms, up to ~8 mm apart. */
    MouseArea {
        anchors.fill: parent
        property real lastTime: 0
        property real lastX: 0
        property real lastY: 0
        readonly property real slop: Screen.pixelDensity * 8
        onPressed: function (mouse) {
            var t = Date.now();
            if (glance.tapToWake && t - lastTime < 450
                    && Math.abs(mouse.x - lastX) < slop && Math.abs(mouse.y - lastY) < slop) {
                lastTime = 0;
                glance.wake();
            } else {
                lastTime = t; lastX = mouse.x; lastY = mouse.y;
            }
        }
    }

    Column {
        id: clock
        visible: glance.glanceEnabled
        // Centred, plus a small wander set once a minute (see refresh()).
        property real shiftX: 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: shiftX
        spacing: Math.round(glance.height * 0.01)

        Text {
            id: timeText
            anchors.horizontalCenter: parent.horizontalCenter
            color: "#a0a0a0"
            font.family: "prelude"
            font.weight: Font.Light
            font.pixelSize: Math.round(glance.width * 0.22)
        }
        Text {
            id: dateText
            anchors.horizontalCenter: parent.horizontalCenter
            color: "#808080"
            font.family: "prelude"
            font.pixelSize: Math.round(glance.width * 0.055)
        }
        Text {
            id: batteryText
            anchors.horizontalCenter: parent.horizontalCenter
            color: "#707070"
            font.family: "prelude"
            font.pixelSize: Math.round(glance.width * 0.045)
            text: battery.percentage + "%" + (battery.charging ? " ⚡" : "")
        }
    }

    BatteryService {
        id: battery
    }

    // Once a minute, on the minute: new time, and a new place for the clock.
    // Not bound to active: a one-shot Timer sets running to false when it
    // fires, which would break such a binding and stop the clock after its
    // first minute. refresh() rearms it for the next one.
    Timer {
        id: minuteTimer
        repeat: false
        onTriggered: glance.refresh()
    }

    function refresh() {
        var now = new Date();
        timeText.text = Qt.formatTime(now, "h:mm");
        dateText.text = Qt.formatDate(now, "dddd, MMMM d");
        // Centred in the upper third, wandering a little each minute.
        clock.shiftX = Math.round((Math.random() - 0.5) * glance.width * 0.12);
        clock.y = Math.round(glance.height * 0.18 + (Math.random() - 0.5) * glance.height * 0.08);
        minuteTimer.interval = (60 - now.getSeconds()) * 1000 + 200;
        if (glance.active && glance.glanceEnabled)
            minuteTimer.restart();
        else
            minuteTimer.stop();
    }

    function wake() {
        glanceService.call("luna://com.palm.display/control/setState",
                           JSON.stringify({"state": "on"}),
                           function () {}, function () {});
    }

    LunaService {
        id: glanceService
        name: "com.webos.surfacemanager.cardshell"

        onInitialized: {
            glanceService.subscribe("luna://com.palm.display/control/status",
                                    JSON.stringify({"subscribe": true}),
                                    glance.handleDisplayStatus, function () {});
            glanceService.subscribe("luna://com.palm.systemservice/getPreferences",
                                    JSON.stringify({"keys": ["glanceScreenAvailable", "glanceScreen", "tapToWake"],
                                                    "subscribe": true}),
                                    glance.handlePreferences, function () {});
        }
    }

    // First reply carries "state"; later pushes only "event" (see NotificationLed).
    function handleDisplayStatus(message) {
        var response = JSON.parse(message.payload);
        if (response.state !== undefined)
            displayOn = (response.state !== "off");
        else if (response.event === "displayOff")
            displayOn = false;
        else if (response.event === "displayOn" || response.event === "displayDimmed")
            displayOn = true;
    }

    function handlePreferences(message) {
        var response = JSON.parse(message.payload);
        if (response.glanceScreenAvailable !== undefined)
            available = response.glanceScreenAvailable === true;
        if (response.glanceScreen !== undefined)
            glanceEnabled = response.glanceScreen === true;
        if (response.tapToWake !== undefined)
            tapToWake = response.tapToWake === true;
    }
}
