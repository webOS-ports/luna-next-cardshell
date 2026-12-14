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

pragma ComponentBehavior: Bound

import QtQuick 2.5
import QtQuick.Window 2.2
import QtQml 2.2
import QtQuick.Effects
import LuneOS.Service 1.0
import LuneOS.System 1.0
import LunaNext.Common 0.1

import "../Connectors"
import "../Notifications"

/*
 * The glance: what the panel shows while the display is off, on a device
 * whose display manager keeps the panel lit in its low-power mode for it
 * (com.palm.display's glance setting). The display manager decides when; this
 * only draws it, from luna://com.palm.display/control/status:
 *
 *  - displayOff with "glance": true      the panel shows the glance: show it
 *  - displayOff with "glance": false     the panel is dark: hide it
 *  - displayOn, displayDimmed            hide it at once
 *  - glanceTick                          a minute has passed: redraw
 *  - the first reply, "event": "request" "glance": true with the display off
 *                                        shows it, as displayOff would
 *
 * The device may suspend under the glance, and a QML Timer does not count the
 * time suspended, so the clock is redrawn when the display manager's tick
 * wakes the device once a minute rather than by a timer of its own. The
 * fallback timer below only matters when no tick comes.
 *
 * It is exhibition mode's clock (AnalogClock, DigitalClock) in their
 * low-power form, the face last picked on exhibition's clock page, with the
 * date, the battery and an icon per application with notifications below
 * it. All of it light grey on black, nothing animated, and the whole of it
 * moved a few pixels at every redraw so no pixel stays lit in one place.
 *
 * The display manager dims the panel and puts it in its low-power mode only
 * once the glance is on it: done before, the panel holds the screen it showed,
 * the lock screen or an application, dimmed, until the glance replaces it. So
 * on displayOff with the glance this says when the first frame with the glance
 * in it has been swapped (control/glanceDrawn), and says at start that it will
 * (a glanceDrawn subscription). A display manager without glanceDrawn answers
 * the subscription with an error and dims at once, as before.
 *
 * That first frame is the glance's black only, where it can be: the face is
 * drawn once the panel is in its low-power mode, and confirmed too. Drawn
 * before, the face showed at the display's brightness and then stepped down
 * to the low-power mode's own.
 *
 * There is no input here: double tap to wake is the display manager's.
 *
 * On a device that never sends "glance": true none of the content is ever
 * made: the Loader below stays inactive.
 */
Item {
    id: glanceView

    // The notifications the lock screen lists (CardsArea's
    // NotificationsMergedModel): an icon per application in it.
    property var notificationsModel: null

    // The face to draw, an index into Clocks' list; -1 for none picked yet,
    // which draws the digital one.
    property int clockFace: ExhibitionState.lastClockFace

    // What "now" is. A function so the tests can give a time of their own.
    property var currentTime: function () { return new Date(); }

    // Whether the panel shows the glance now, as the display manager said.
    readonly property bool glanceUp: _glanceUp
    // Set the first time it does, and left set: only then is the content made.
    readonly property bool glanceSeen: _glanceSeen

    // The time drawn, and where the content sits: both change only in refresh().
    readonly property var shownTime: _shownTime
    readonly property point burnInOffset: burnInOffsets[_offsetIndex]

    // Nine places, a step apart, around the centre. One step on at every redraw.
    readonly property int burnInStep: Math.max(2, Math.round(Units.gu(0.5)))
    readonly property var burnInOffsets: [
        Qt.point(0, 0),
        Qt.point(burnInStep, 0),
        Qt.point(burnInStep, burnInStep),
        Qt.point(0, burnInStep),
        Qt.point(-burnInStep, burnInStep),
        Qt.point(-burnInStep, 0),
        Qt.point(-burnInStep, -burnInStep),
        Qt.point(0, -burnInStep),
        Qt.point(burnInStep, -burnInStep)
    ]

    /*
     * A tick comes at the minute boundary. Should one arrive a moment before
     * it, reading the clock as it is would draw the minute that is ending for
     * a whole minute, so a tick's time is taken this much later.
     */
    readonly property int tickSlackMs: 1500
    // How long past a minute boundary the fallback waits for a tick.
    readonly property int fallbackGraceMs: 10000

    property bool _glanceUp: false
    property bool _glanceSeen: false
    /*
     * The display manager waits for the glance to be drawn: _drawPending from
     * displayOff until the frame is swapped, _drawSynced once a frame has
     * taken the scene in since (the window's afterSynchronizing). Both
     * signals come from the render thread on a threaded render loop and
     * reach here queued, in the order they were sent, so a frame already
     * being drawn when displayOff arrived is not the one confirmed.
     */
    property bool _drawPending: false
    property bool _drawSynced: false
    // What the frame waited for shows: the glance's face, or only its black.
    property bool _drawFace: true

    /*
     * The face. On a panel outside its low-power mode the face would show
     * at the display's brightness, then at the low-power mode's own: a step
     * in brightness. So where the display manager takes the glance in two
     * steps (it accepted the glanceDrawn subscription) and the compositor
     * says what the panel is in (displayPowerState), displayOff draws the
     * glance's black only, and the face comes once the panel is in a doze
     * mode. Otherwise the face shows at once, as it always did.
     */
    property bool _confirmsDraws: false
    readonly property var _window: glanceView.Window.window
    property string panelPowerState: _window && _window.displayPowerState !== undefined
                                     ? _window.displayPowerState : ""
    readonly property bool _drawsInSteps: _confirmsDraws && panelPowerState !== ""
    readonly property bool _panelDozing: panelPowerState === "doze" || panelPowerState === "dozeSuspend"
    property bool _faceShown: true
    /*
     * The face takes more than one frame to come up (its textures), and in
     * "dozeSuspend" every frame takes the panel to doze and back, which
     * shows. So the face is confirmed once its frames have stopped for
     * this long. The display manager suspends the panel anyway after 500 ms.
     */
    readonly property int faceSettleMs: 150
    property bool _faceSettling: false

    on_PanelDozingChanged: {
        if (_panelDozing && _glanceUp && !_faceShown) {
            _faceShown = true;
            _waitForFrame(true);
        }
    }

    // The glance is on the panel; the display manager is told. For the tests.
    signal drawn(bool face)
    property var _shownTime: null
    property int _offsetIndex: 0

    visible: _glanceUp

    function setGlance(up) {
        if (!up) {
            _glanceUp = false;
            _drawPending = false;
            _faceSettling = false;
            faceSettleTimer.stop();
            _faceShown = true;
            fallbackTimer.stop();
            return;
        }
        _glanceSeen = true;
        _glanceUp = true;
        refresh(false);
    }

    function refresh(fromTick) {
        if (!_glanceUp) {
            fallbackTimer.stop();
            return;
        }
        var now = currentTime();
        if (fromTick)
            now = new Date(now.getTime() + tickSlackMs);
        _shownTime = now;
        _offsetIndex = (_offsetIndex + 1) % burnInOffsets.length;

        fallbackTimer.interval = 60000 - (now.getSeconds() * 1000 + now.getMilliseconds())
                                 + fallbackGraceMs;
        fallbackTimer.restart();
    }

    // A display manager that knows glanceDrawn takes the glance in steps.
    function handleGlanceDrawnReply(message) {
        var response = JSON.parse(message.payload);
        _confirmsDraws = response.returnValue !== false && response.subscribed === true;
    }

    function handleDisplayStatus(message) {
        var response = JSON.parse(message.payload);
        if (response.returnValue === false)
            return;

        // The first reply: the state the display is in, and whether the glance is up.
        if (response.event === "request" || response.state !== undefined) {
            setGlance(response.glance === true && response.state !== "on" && response.state !== "dimmed");
            return;
        }

        switch (response.event) {
        case "displayOff":
            setGlance(response.glance === true);
            if (_glanceUp) {
                _faceShown = !_drawsInSteps || _panelDozing;
                _waitForFrame(_faceShown);
            } else {
                _drawPending = false;
            }
            break;
        case "displayOn":
        case "displayDimmed":
            setGlance(false);
            break;
        case "glanceTick":
            refresh(true);
            break;
        }
    }

    /*
     * Redraws should a tick not come: a display manager from before glanceTick,
     * or a tick lost. Each redraw restarts it for a little after the next
     * minute begins, so while ticks come it never fires. It does not count
     * time suspended, which is why the ticks are what keeps the clock right.
     */
    Timer {
        id: fallbackTimer
        repeat: false
        onTriggered: glanceView.refresh(false)
    }
    property alias _fallbackTimer: fallbackTimer  // for the tests

    // The display manager is told once a frame with this in it is swapped.
    function _waitForFrame(face) {
        _faceSettling = false;
        faceSettleTimer.stop();
        _drawPending = true;
        _drawSynced = false;
        _drawFace = face;
        if (_window)
            _window.update();
    }

    function _frameSynced() {
        if (_drawPending)
            _drawSynced = true;
    }

    function _frameSwapped() {
        if (_faceSettling) {
            faceSettleTimer.restart();
            return;
        }
        if (!_drawPending || !_drawSynced)
            return;
        _drawPending = false;
        _drawSynced = false;
        if (!_glanceUp)
            return;
        if (_drawsInSteps && _drawFace) {
            _faceSettling = true;
            faceSettleTimer.restart();
            return;
        }
        _confirmDrawn(_drawFace);
    }

    // A display manager that takes the glance in steps is told which step.
    function _glanceDrawnPayload(face) {
        return _drawsInSteps ? JSON.stringify({"face": face}) : "{}";
    }

    function _confirmDrawn(face) {
        service.call("luna://com.palm.display/control/glanceDrawn",
                     _glanceDrawnPayload(face),
                     function (message) { },
                     function (error) { });
        drawn(face);
    }

    Timer {
        id: faceSettleTimer
        interval: glanceView.faceSettleMs
        repeat: false
        onTriggered: {
            // setGlance(false) stops it.
            glanceView._faceSettling = false;
            glanceView._confirmDrawn(true);
        }
    }

    Connections {
        // Only while waiting: the shell's window swaps every frame the
        // compositor draws.
        target: glanceView._drawPending || glanceView._faceSettling ? glanceView._window : null
        function onAfterSynchronizing() { glanceView._frameSynced(); }
        function onFrameSwapped() { glanceView._frameSwapped(); }
    }

    LunaService {
        id: service
        name: "com.webos.surfacemanager.cardshell"

        // Says this shell confirms its glance draws; the display manager
        // waits for them for as long as the subscription lasts.
        function subscribeGlanceDrawn() {
            service.subscribe("luna://com.palm.display/control/glanceDrawn",
                              JSON.stringify({"subscribe": true}),
                              glanceView.handleGlanceDrawnReply,
                              function (error) {
                                  glanceView._confirmsDraws = false;
                                  console.warn("GlanceView: glanceDrawn subscription failed: " + JSON.stringify(error));
                              });
        }

        function subscribeDisplayStatus() {
            service.subscribe("luna://com.palm.display/control/status",
                              JSON.stringify({"subscribe": true}),
                              glanceView.handleDisplayStatus,
                              function (error) {
                                  console.warn("GlanceView: display status subscription failed: " + JSON.stringify(error));
                              });
        }
    }

    // Subscribed again whenever the display manager comes back, as the lock
    // screen does: a subscription dies with the service that answered it.
    ServiceStatus {
        serviceName: "com.palm.display"
        clientName: "com.webos.surfacemanager.cardshell"

        onAvailableChanged: {
            if (available) {
                service.subscribeGlanceDrawn();
                service.subscribeDisplayStatus();
            } else {
                // Nobody left to say when to take it down.
                glanceView._confirmsDraws = false;
                glanceView.setGlance(false);
            }
        }
    }

    // The glance's black, there from its first frame: the face comes on it.
    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    Loader {
        id: contentLoader
        anchors.fill: parent
        active: glanceView._glanceSeen
        visible: glanceView._faceShown
        sourceComponent: glanceContent
    }

    Component {
        id: glanceContent

        Rectangle {
            id: content
            objectName: "glanceContent"
            color: "black"

            readonly property var now: glanceView.shownTime || new Date()
            readonly property real faceSize: Math.min(width, height) * 0.6

            property string timeFormat: "HH24"
            property string localeName: ""
            property bool showNotifications: true

            SystemPreferences {
                clientName: "com.webos.surfacemanager.cardshell"
                keys: ["timeFormat", "locale", "showAlertsWhenLocked"]
                onUpdated: (response) => {
                    if (response.timeFormat !== undefined)
                        content.timeFormat = response.timeFormat;
                    if (response.locale && response.locale.languageCode !== undefined)
                        content.localeName = response.locale.languageCode + "_" +
                                (response.locale.countryCode || "").toUpperCase();
                    // The lock screen's "Show alerts when locked": off, not
                    // even the icons.
                    if (typeof response.showAlertsWhenLocked === "boolean")
                        content.showNotifications = response.showAlertsWhenLocked;
                }
                onError: (message) => console.warn("GlanceView: cannot read the preferences: " + message)
            }

            BatteryService {
                id: battery
                objectName: "glanceBatteryService"
                // The status bar's plays it.
                playChargedSound: false
            }

            IconPathServices {
                id: iconPathServices
            }

            Column {
                id: column
                objectName: "glanceColumn"
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.horizontalCenterOffset: glanceView.burnInOffset.x
                y: Math.round(parent.height * 0.12) + glanceView.burnInOffset.y
                spacing: Units.gu(1.5)

                Loader {
                    id: faceLoader
                    objectName: "glanceFace"
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: content.faceSize
                    readonly property bool digital: glanceView.clockFace !== 0 && glanceView.clockFace !== 2
                    height: digital ? Math.round(content.faceSize * 0.4) : content.faceSize
                    sourceComponent: digital ? digitalFace : analogFace
                }

                Text {
                    id: dateText
                    objectName: "glanceDate"
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDate(content.now, Qt.locale(content.localeName), Locale.LongFormat)
                    font.family: "prelude"
                    font.pixelSize: Units.gu(2.2)
                    color: "#808080"
                }

                Row {
                    id: batteryRow
                    objectName: "glanceBattery"
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Units.gu(0.5)
                    visible: !battery.error

                    readonly property string text: battery.percentage + "%"
                    readonly property bool charging: battery.charging

                    Image {
                        id: batteryIcon
                        objectName: "glanceBatteryIcon"
                        anchors.verticalCenter: parent.verticalCenter
                        height: batteryText.height
                        fillMode: Image.PreserveAspectFit
                        source: glanceView.batteryIconFor(battery.level, battery.charging)
                        layer.enabled: true
                        layer.effect: MultiEffect { saturation: -1.0 }
                        opacity: 0.6
                    }
                    Text {
                        id: batteryText
                        text: batteryRow.text
                        font.family: "prelude"
                        font.pixelSize: Units.gu(2.2)
                        color: "#808080"
                    }
                }

                Row {
                    id: iconRow
                    objectName: "glanceNotificationIcons"
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Units.gu(1)
                    visible: content.showNotifications

                    Repeater {
                        id: iconRepeater
                        model: glanceView.notificationsModel
                        delegate: Image {
                            id: notifIcon
                            required property var model
                            required property int index
                            // One per application and icon, as the notification
                            // bar shows them (NotificationsMergedModel.firstIndexOfIcon).
                            visible: glanceView.notificationsModel.count > 0 &&
                                     (notifIcon.model.appKey === "" ||
                                      glanceView.notificationsModel.firstIndexOfIcon(notifIcon.model.iconKey) === notifIcon.index)
                            width: Units.gu(2.5)
                            height: width
                            sourceSize.width: width
                            sourceSize.height: height
                            fillMode: Image.PreserveAspectFit
                            layer.enabled: true
                            layer.effect: MultiEffect { saturation: -1.0 }
                            opacity: 0.6

                            function setSourceIcon(resolvedUrl) {
                                notifIcon.source = resolvedUrl;
                            }

                            // As the notification bar's icons are found.
                            Component.onCompleted: {
                                var entry = notifIcon.model;
                                if (entry.window) {
                                    var window = entry.window;
                                    iconPathServices.setIconUrlFromWindow(window, function(resolvedUrl) {
                                        iconPathServices.setIconUrlOrDefault(resolvedUrl, window.appId, notifIcon.setSourceIcon);
                                    });
                                } else if (entry.notifObject) {
                                    iconPathServices.setIconUrlOrDefault(entry.notifObject.iconPath,
                                                                         entry.notifObject.ownerId, notifIcon.setSourceIcon);
                                }
                            }
                        }
                    }
                }
            }

            Component {
                id: analogFace
                AnalogClock {
                    lowPower: true
                    timerRunning: false
                    hours: content.now.getHours()
                    minutes: content.now.getMinutes()
                }
            }

            Component {
                id: digitalFace
                DigitalClock {
                    lowPower: true
                    timerRunning: false
                    twelveHour: content.timeFormat === "HH12"
                    hours: content.now.getHours()
                    minutes: content.now.getMinutes()
                }
            }
        }
    }

    // The status bar's battery frames (BatteryIndicator), drawn here in grey.
    function batteryIconFor(level, charging) {
        var base = "../images/statusbar/battery/battery-";
        if (level < 0)
            return base + "error.png";
        if (level > 11)
            return base + (charging ? "charged" : "11") + ".png";
        return base + (charging ? "charging-" : "") + level + ".png";
    }
}
