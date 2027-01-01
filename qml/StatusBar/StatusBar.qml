/*
 * Copyright (C) 2013-2014 Christophe Chapuis <chris.chapuis@gmail.com>
 * Copyright (C) 2014-2015 Herman van Hazendonk <github.com@herrie.org>
 * Copyright (C) 2015 Alan Stice <alan@alanstice.com>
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
import LuneOS.Service 1.0
import LuneOS.System 1.0
import LunaNext.Common 0.1
import LuneOS.Components 1.0

import "../Utils"
import "../AppTweaks"

import "SystemMenu"


/// The status bar can be divided in three main regions: app menu, title, system indicators/system menu
/// [-- app menu -- / -- (custom) carrier name -- |   --- title ---    |  -- indicators --]
Item {
    id: statusBar

    property Item windowManagerInstance
    property Item gestureHandlerInstance
    // the tablet's notification area, which lives in the bar; null on phones
    readonly property Item notificationArea: notificationAreaInstance.item
    // CardsArea's, for the area in the bar when the notifications are up here
    property QtObject notificationsModel: null
    property bool fullLauncherVisible: false
    property bool justTypeLauncherActive: false
    property Item batteryService
    property Item wifiService

    /*
     * The bar has two heights on a panel with a notch, and the difference is the
     * whole trick.
     *
     * contentHeight is how tall the bar's own contents are - the carrier name,
     * the clock, the indicator icons - and it is what the bar has always been.
     * barHeight is how tall the bar has to be for the hardware to fall inside it,
     * which on a device with a deep cutout is more. The contents keep
     * contentHeight and sit at the bottom of barHeight, so the icons do not
     * inflate from 45px to fill a 102px bar and they end up as far from the notch and the
     * corner curves as the bar allows.
     *
     * Android splits the same two numbers (status_bar_height_portrait against the
     * content height, placed with bottomAlignedMargin) for the same reason.
     *
     * Bottom-aligning is not only about size: it is also what makes the corner
     * inset small. The curve only eats into the top of the bar, so content that
     * starts lower down loses far less to it - on radon 3px a side rather than
     * the 17px it would lose centred, or the 75px a naive full-radius inset takes.
     */
    // webOS's tablet bar was 28 TouchPad px (LunaCE StatusBar, 20x28 background tile)
    readonly property real contentHeight: Settings.tabletUi ? Units.gu(2.8) : Units.gu(3)
    readonly property real barHeight: contentBelowCutout
                                      ? ScreenShape.topCutoutBottom(oneRowHeight, shapeAngle) + contentHeight
                                      : oneRowHeight
    // Where the content band starts; everything that routes around the camera
    // asks about this band.
    readonly property real contentTop: barHeight - contentHeight

    readonly property real shapeAngle: orientationHelper.orientationAngle

    /*
     * One row or two.
     *
     * Normally the contents share a single row with the camera: the bar is
     * oneRowHeight - tall enough for the cutout to fall inside it - the clock
     * steps off the lens and the carrier name stops short of it. That only works
     * while the things that cannot move or shrink - the indicator block, the app
     * menu, the clock - fit beside the camera. On brax3 (a 161px teardrop at
     * 280..441 of 720) one SIM fits, but with four SIMs, Wi-Fi and Bluetooth the
     * indicators reach x=330 and were drawn straight across it.
     *
     * When that happens the contents drop to a second row under the camera and
     * the strip beside it is left empty, as other phone shells do for a crowded
     * bar. The bar grows by the cutout's depth, but only while it is crowded:
     * a device with room keeps the one-row bar.
     *
     * Decided from the one-row geometry only - widths and the one-row insets,
     * never barHeight or anything positioned from it - so the decision cannot
     * feed back into itself.
     */
    readonly property real oneRowHeight: ScreenShape.topBarHeight(contentHeight, shapeAngle)
    readonly property bool contentBelowCutout: {
        var top = oneRowHeight - contentHeight;
        var obstacles = ScreenShape.obstaclesInBand(top, contentHeight, shapeAngle);
        if (obstacles.length === 0)
            return false;

        var inkTop = top + contentHeight * (1 - contentInkFraction) / 2;
        var insetLeft = ScreenShape.topLeftInset(inkTop, shapeAngle);
        var insetRight = ScreenShape.topRightInset(inkTop, shapeAngle);

        // The indicators, and the tablet-style notification icons to their left.
        var indicatorsRight = statusBar.width - insetRight;
        var indicatorsLeft = indicatorsRight - systemIndicatorsBoundingRect.width;
        var notificationsLeft = indicatorsLeft
                - (notificationAreaInstance.item ? notificationAreaInstance.width : 0);
        var spans = [ { "x": notificationsLeft, "width": indicatorsRight - notificationsLeft } ];

        if (appMenu.visible)
            spans.push({ "x": insetLeft, "width": appMenu.width });

        // The phone clock, placed as phoneTweaksClock.x would place it in one row.
        if (phoneTweaksClock.width > 0 && phoneTweaksClock.visible) {
            var w = phoneTweaksClock.width;
            var maxX = notificationsLeft - Units.gu(0.5);
            var centred = Math.max(insetLeft, Math.min((statusBar.width - w) / 2, maxX - w));
            spans.push({ "x": ScreenShape.shiftClear(centred, w, obstacles, insetLeft, maxX, true),
                         "width": w });
        }

        return !ScreenShape.spansClear(spans, obstacles);
    }

    /*
     * How far in from each end the contents have to start to clear the rounded
     * corners, measured at the height the ink actually starts at.
     *
     * Not the top of the content band. In portrait the band is pushed down by a
     * bar that grew for the notch, so the two are close; in landscape the bar
     * does not grow - the cutout is against a side edge, not the top - so the
     * band starts at y=0, where the corner arc is at its very widest and the
     * inset would come out as the whole 75px radius on radon.
     *
     * The icons and text do not fill their band to the pixel, so measure from
     * where their ink begins: 80% of the band, centred, which is the fraction
     * phosh uses for the same calculation. On radon that is 2px a side in
     * portrait and about 50 in landscape, against 75 measured at the band edge.
     */
    readonly property real contentInkFraction: 0.8
    readonly property real contentInkTop: (barHeight - contentHeight)
                                          + contentHeight * (1 - contentInkFraction) / 2

    readonly property real contentInsetLeft:
        ScreenShape.topLeftInset(contentInkTop, orientationHelper.orientationAngle)
    readonly property real contentInsetRight:
        ScreenShape.topRightInset(contentInkTop, orientationHelper.orientationAngle)

    property string carrierName: "LuneOS"
    // operator reported for the default voice SIM, and the combined list when
    // more than one SIM is up; updateCarrierName() picks between them
    property string singleSimCarrierName: "LuneOS"
    property string multiSimCarrierName: ""
    // the same operators one by one, for the bar when it splits them over its rows
    property var multiSimCarrierNames: []

    /*
     * With the contents dropped under the camera (contentBelowCutout) the bar
     * has two rows. The operators stay together in the row below while they
     * fit there; only when they don't - they elided each other away on brax3,
     * while the strip stood empty - does the first SIM's move up to the strip
     * beside the camera, and the rest stay below.
     * Not for a custom carrier string, which is one string, nor while the
     * carrier area is showing something else ("Launcher").
     */
    readonly property bool splitCarrier: contentBelowCutout && multiSimCarrierNames.length >= 2
                                         && !multiSimCarrierFits
                                         && AppTweaks.enableCustomCarrierStringValue !== true
                                         && state !== "launcher-visible"
    /*
     * Whether all the operators fit in the row below, up to the clock or the
     * camera. Measured against that row's own room (naturalRight), never the
     * width the split gives it, so the answer cannot feed back into itself.
     */
    readonly property bool multiSimCarrierFits: Math.ceil(multiSimCarrierMetrics.advanceWidth)
                                                <= carrierString.naturalRight - carrierString.x
    TextMetrics {
        id: multiSimCarrierMetrics
        font: carrierText.font
        text: statusBar.multiSimCarrierName
    }
    onSplitCarrierChanged: updateCarrierName()
    // Where both names end when split: right-aligned to the nearer of the two
    // rows' limits (the camera above, the clock below), so they line up.
    readonly property real splitCarrierRight: Math.min(carrierTopText.naturalRight,
                                                       carrierString.naturalRight)
    property string defaultColor: "#FF515558"
    property real fontSize: carrierText.font.pixelSize

    // blackMode: statusBar is black and nonsensitive to mouse events
    property bool blackMode: windowManagerInstance.state==="firstuse" || state==="dockmode"
    property QtObject compositorInstance

    // The classic tree-based system menu and the tabbed "New Device
    // Menu" implement the same external interface; the tweak picks
    // which one gets loaded into systemMenuLoader.
    property Item systemMenu: systemMenuLoader.item

    readonly property bool systemMenuVisible: systemMenu !== null && systemMenu.state === "visible"

    //! Close the system menu if it is open, as the outside tap does
    //! (flagMenuReset: its drawers close once it has faded out, not before)
    function hideSystemMenu() {
        if (systemMenu && systemMenu.state === "visible") {
            systemMenu.flagMenuReset();
            systemMenu.toggleState();
        }
    }

    // A swipe up closes the menu and still does what it does to the card and
    // the launcher, as on LunaSysMgr (Key_CoreNavi_Launcher in
    // SystemUiController::handleKeyEvent, webOS 2.2.4 and LunaCE).
    Connections {
        target: windowManagerInstance ? windowManagerInstance.gestureAreaInstance : null
        ignoreUnknownSignals: true
        function onSwipeUpGesture(modifiers) { statusBar.hideSystemMenu(); }
    }

    // Exhibition mode: the page on show, and a tap on the app menu asking for
    // the exhibition page list. Both are wired up to DockMode by CardsArea.
    property string dockModeAppMenuTitle: "Time"
    signal dockModeMenuToggled()

    signal showPowerMenu()

    //! Whether telephonyd is on the bus: a ServiceStatus; a stand-in in the tests.
    property QtObject telephony: telephonyStatus

    /*
     * The open subscriptions to telephonyd. A telephonyd that goes takes them
     * with it and says nothing, so the operator's name stayed whatever it said
     * last: after a restart that was "No service", while the bars, which
     * TelephonyService subscribes to again, came back.
     */
    property var _networkStatusCall: null
    property var _simListCall: null

    ServiceStatus {
        id: telephonyStatus
        serviceName: "com.palm.telephony"
        clientName: "com.webos.surfacemanager.cardshell"
    }

    Connections {
        target: statusBar.telephony
        ignoreUnknownSignals: true
        function onAvailableChanged() {
            if (statusBar.telephony.available) {
                probeNetworkStatus();
                probeSimList();
            }
        }
    }

    function probeNetworkStatus()
    {
        if (_networkStatusCall)
            _networkStatusCall.cancel();
        _networkStatusCall = networkStatusQuery.subscribe(
                    "luna://com.palm.telephony/networkStatusQuery",
                    "{\"subscribe\":true}",
                    onNetworkStatusChanged, onError)
    }

    function onNetworkStatusChanged(message) {
        var response = JSON.parse(message.payload)

        if (!response.returnValue) {
            if (response.errorText === "Backend not initialized")
                resubscribeTimer.start();
            return;
        }

        var extended = response.extended || {};

        /*
         * Without service the last operator's name must go: it stayed up for
         * the 30 s a modem takes to switch SIMs, and through any coverage
         * loss, as if the phone were still on that network. Same wording as
         * the SIM entry in the system menu.
         */
        if (extended.state === "noservice")
            singleSimCarrierName = "No service"
        else if (extended.registration)
            singleSimCarrierName = extended.networkName || ""
        else
            return;
        updateCarrierName()
    }

    function onError(message) {
        console.log("Failed to call networkStatus service: " + message)
    }

    function probeSimList()
    {
        if (_simListCall)
            _simListCall.cancel();
        _simListCall = simListQuery.subscribe(
                    "luna://com.palm.telephony/simListQuery",
                    "{\"subscribe\":true}",
                    onSimListChanged, onSimListError)
    }

    /*
     * With two SIMs a single operator name hides half of what the device is
     * connected to, so the carrier area lists them all, e.g. "Vodafone | KPN".
     */
    function onSimListChanged(message) {
        var response = JSON.parse(message.payload)

        if (!response.returnValue || !response.sims) {
            multiSimCarrierName = ""
            multiSimCarrierNames = []
            updateCarrierName()
            return;
        }

        var names = []

        if (response.simCount >= 2) {
            for (let i = 0; i < response.sims.length; i++) {
                let sim = response.sims[i]

                if (!sim.present || !sim.powered)
                    continue;

                names.push(sim.operatorName && sim.operatorName.length > 0 ? sim.operatorName
                                                                          : sim.name)
            }
        }

        multiSimCarrierName = names.length > 0 ? names.join(" | ") : ""
        multiSimCarrierNames = names
        updateCarrierName()
    }

    /*
     * The carrier area has three possible sources, in order of precedence: a
     * custom string from Tweaks, the combined operator list when more than one
     * SIM is up, and the single operator reported by networkStatusQuery.
     * Both subscriptions funnel through here so that whichever answers last
     * cannot clobber the other.
     */
    function updateCarrierName() {
        carrierName = multiSimCarrierName.length > 0 ? multiSimCarrierName
                                                     : singleSimCarrierName

        if (AppTweaks.enableCustomCarrierStringValue === true)
            carrierText.text = AppTweaks.customCarrierStringValue
        else if (splitCarrier)
            carrierText.text = multiSimCarrierNames.slice(1).join(" | ")
        else
            carrierText.text = carrierName
    }

    function onSimListError(message) {
        console.log("Failed to call simListQuery service: " + message)
    }

    /*
     * Close the system menu on a tap anywhere outside it, as any drop-down does.
     * Before this the only way out was tapping the indicators again (or a
     * flick from the top edge).
     *
     * Declared first so it sits under everything else in the bar: the menu
     * itself and the indicators' own MouseArea (which still toggles the menu)
     * keep their taps. It covers the whole screen from the bar's origin and
     * takes the tap, so whatever is underneath does not also react to the one
     * that only meant "close the menu"; a press inside the menu's rectangle is
     * passed on rather than counted as outside. It exists only while the menu is open;
     * the lock screen hides the menu by its visible property, hence both checks.
     */
    MouseArea {
        id: systemMenuDismissArea
        x: 0
        y: 0
        width: statusBar.width
        height: windowManagerInstance ? windowManagerInstance.height : statusBar.height
        enabled: systemMenu !== null && systemMenu.state === "visible" && systemMenu.visible
        visible: enabled

        // The gesture area is over the bar, so a tap there never gets here.
        // It runs the last tap action instead of minimizing the card, as it
        // does for the notifications and the alerts.
        onEnabledChanged: {
            if (!windowManagerInstance)
                return;
            if (enabled)
                windowManagerInstance.addTapAction("hideSystemMenu", statusBar.hideSystemMenu, null);
            else
                windowManagerInstance.removeTapAction("hideSystemMenu");
        }

        onPressed: (mouse) => {
            // A press on a part of the menu with nothing of its own to take it
            // is still inside the menu: let it through instead of closing.
            if (systemMenuLoader.contains(mapToItem(systemMenuLoader, mouse.x, mouse.y))) {
                mouse.accepted = false;
                return;
            }
            systemMenu.flagMenuReset()
            systemMenu.toggleState()
        }
    }

    /*
     * The bar's paint, full width and the full barHeight - including the strip the
     * notch sits in, and right into the rounded corners.
     *
     * Deliberately separate from the contents below: the window is full-bleed and
     * only the *content* is inset, which is what Android does too
     * (PhoneStatusBarView pads its contents; the window keeps the whole width).
     * Painting the bar colour under the cutout and behind the curve is what stops
     * a bright app showing as a sliver around the camera, and it means the bar
     * reads as one object rather than as a stripe with notches cut out of it.
     */
    Rectangle {
        id: barFill
        anchors.fill: parent
        color: (!Settings.tabletUi || statusBar.blackMode)?"black":"transparent";

        Rectangle {
            anchors.fill: parent
            color: statusBar.defaultColor
            opacity: (statusBar.state==="application-visible")||(statusBar.state==="launcher-visible")
            Behavior on opacity { NumberAnimation {duration: 300} }
            visible: Settings.tabletUi && !statusBar.blackMode
        }

        Image {
            source: "../images/statusbar/status-bar-background.png"
            fillMode: Image.TileHorizontally
            verticalAlignment: Image.AlignLeft
            anchors.fill: parent
            visible: Settings.tabletUi && !statusBar.blackMode
        }
    }

    /*
     * Where the bar's contents live: full width, contentHeight tall, at the bottom
     * of the bar.
     *
     * On every device without a declared cutout this is the whole bar, exactly as
     * before - barHeight equals contentHeight and this item fills its parent. It
     * keeps the id "background" because everything inside it is positioned
     * relative to "parent", and parent.height being the content height rather than
     * the bar height is the point: the carrier's margins and font size are both
     * derived from it and must not grow when the bar does.
     */
    /*
     * The first SIM's operator, in the strip beside the camera, when the bar has
     * two rows (see splitCarrier). Same font and left margin as the carrier name
     * below it; it ends at the camera and elides there.
     */
    Text {
        id: carrierTopText
        objectName: "carrierTopText"
        readonly property var obstacles: ScreenShape.obstaclesInBand(0, statusBar.contentTop,
                                                                     statusBar.shapeAngle)
        visible: statusBar.splitCarrier && carrierString.visible
        text: statusBar.multiSimCarrierNames.length > 0 ? statusBar.multiSimCarrierNames[0] : ""
        y: 0
        height: statusBar.contentTop
        x: {
            // The corner bites hardest up here, at the top of the screen.
            var inkTop = Math.max(0, (statusBar.contentTop - font.pixelSize) / 2);
            var left = statusBar.contentHeight * 0.25
                    + ScreenShape.topLeftInset(inkTop, statusBar.shapeAngle);
            for (var i = 0; i < obstacles.length; i++) {
                if (obstacles[i].x <= left && obstacles[i].x + obstacles[i].width > left)
                    left = obstacles[i].x + obstacles[i].width + Units.gu(0.5);
            }
            return left;
        }
        // Up to the camera.
        readonly property real naturalRight: {
            var right = statusBar.width - statusBar.contentInsetRight;
            for (var i = 0; i < obstacles.length; i++) {
                if (obstacles[i].x >= x && obstacles[i].x < right)
                    right = obstacles[i].x;
            }
            return right - Units.gu(0.5);
        }
        width: Math.max(0, statusBar.splitCarrierRight - x)
        horizontalAlignment: Text.AlignRight
        verticalAlignment: Text.AlignVCenter
        color: "white"
        font.family: Settings.fontStatusBar
        font.pixelSize: carrierText.font.pixelSize
        font.bold: true
        elide: Text.ElideRight
    }

    Item {
        id: background
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: statusBar.contentHeight

        Text {
            id: titleTextDate
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            /*
             * The lock screen's date occupies the same middle-of-the-bar slot as
             * the clock below, so it has the same problem with a centred lens and
             * gets the same treatment. Kept simpler than the clock's because
             * nothing else competes for the space in this state: centre it, then
             * move it off the camera within the room the corners leave.
             */
            x: {
                var minX = statusBar.contentInsetLeft;
                var maxX = background.width - statusBar.contentInsetRight;
                var centred = Math.round((background.width - contentWidth) / 2);

                return ScreenShape.shiftClear(centred, contentWidth,
                                              ScreenShape.obstaclesInBand(
                                                  statusBar.contentTop,
                                                  statusBar.contentHeight,
                                                  statusBar.shapeAngle),
                                              minX, maxX);
            }
            width: contentWidth
            visible: statusBar.state === "lockscreen"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: "white"
            font.family: Settings.fontStatusBar
            font.pixelSize: statusBar.fontSize
            font.bold: true

            function updateClock() {
                titleTextDate.text = Qt.formatDateTime(new Date(), "M/d/yy")
            }

            text: Qt.formatDateTime(new Date(), "M/d/yy")
        }

        Component {
            id: tweaksClock
            TweaksClock {
                visible: statusBar.state!=="lockscreen"
                // webOS's tablet clock: Prelude bold 15 (LunaCE StatusBarClock)
                fontSize: Settings.tabletUi ? Units.gu(1.5) : statusBar.fontSize
                // and drawn above the middle of the bar on whole pixels, as webOS did
                // (its baseline -2): centred, Prelude 15 lands on half a pixel
                textOffsetY: Settings.tabletUi ? -Units.gu(1) * 0.15 : 0
                textPadding: Settings.tabletUi ? 0 : -1
                // Not while the display is off, when nobody sees the time.
                // Hidden at the lock screen it still ticks: the date shown
                // there follows it.
                ticking: orientationHelper.displayOn
                onTriggered: titleTextDate.updateClock()
            }
        }

        /*
         * The phone clock is centred in the status bar, but never under the
         * indicator block.
         *
         * It used to be anchors.fill: parent with the text centred inside,
         * so it was painted at the middle of the status bar with no idea
         * where anything else was. On a tablet there is enough slack either
         * side for that to look deliberate; on a 720 px phone the centre of
         * the bar is already underneath the indicator block, so the time was
         * drawn on top of the mute and wifi icons at the ordinary interface
         * size, and on top of the carrier name as well once the interface
         * was scaled up.
         *
         * So: centred when the middle of the bar is clear, and pushed left
         * of the indicators when it is not. The carrier side needs no such
         * clamp, because the carrier anchors to the clock's left edge and
         * elides into whatever room remains.
         */
        Loader {
            id: phoneTweaksClock
            anchors.top: parent.top
            anchors.bottom: parent.bottom

            /*
             * Centred, then clamped away from the indicators, then moved off the
             * camera.
             *
             * The first two were already here and are unchanged. The third is the
             * bug this was written for: on a panel with a centred hole punch the
             * middle of the bar is exactly where the lens is, so a clock that has
             * been told only "be centred, but not under the indicators" is drawn
             * behind it. radon is the case in point - a 72px notch centred on 360
             * of 720.
             *
             * shiftClear moves it to whichever side of the obstacle is nearer, so
             * it ends up just left or just right of the lens rather than jumping to
             * an end of the bar. minX is the left corner inset and maxX the point
             * the indicator clamp already established, so the two rules compose
             * instead of fighting: the clock cannot be pushed onto the indicators
             * or under the other corner.
             *
             * Phosh picks a side the same way and warns when neither fits;
             * ScreenShape.shiftClear does the warning.
             */
            x: {
                var minX = statusBar.contentInsetLeft;
                // Clear of the notification icons too, when they are up here
                // (NotificationLayout): they grow to the left from the
                // indicators, and the clock moves out of their way.
                var rightOf = notificationAreaInstance.item && notificationAreaInstance.width > 0
                        ? notificationAreaInstance.x : systemIndicatorsBoundingRect.x;
                var maxX = Math.min(rightOf, systemIndicatorsBoundingRect.x) - Units.gu(0.5);
                var centred = Math.max(minX, Math.min((background.width - width) / 2,
                                                      maxX - width));

                return ScreenShape.shiftClear(centred, width,
                                              ScreenShape.obstaclesInBand(
                                                  statusBar.contentTop,
                                                  statusBar.contentHeight,
                                                  statusBar.shapeAngle),
                                              minX, maxX);
            }

            // Its natural width, so the carrier below can be told what is
            // left rather than both of them guessing.
            width: item ? item.implicitWidth : 0
            sourceComponent: !Settings.tabletUi? tweaksClock : undefined;
        }

        Item {
            id: carrierString
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.topMargin: parent.height * 0.25
            anchors.bottomMargin: parent.height * 0.25
            // Its own margin, plus whatever the rounded corner takes - and past
            // a camera in the top-left corner, if there is one where it starts.
            anchors.leftMargin: {
                var left = parent.height * 0.25 + statusBar.contentInsetLeft;
                var obstacles = ScreenShape.obstaclesInBand(statusBar.contentTop,
                                                            statusBar.contentHeight,
                                                            statusBar.shapeAngle);
                for (var i = 0; i < obstacles.length; i++) {
                    if (obstacles[i].x <= left && obstacles[i].x + obstacles[i].width > left)
                        left = obstacles[i].x + obstacles[i].width + Units.gu(0.5);
                }
                return left;
            }
            /*
             * Half the bar on a tablet, as it always was. On a phone,
             * whatever is left once the clock and the indicators have taken
             * theirs - the carrier name is the one thing here that can be
             * shortened without losing information, and it already elides.
             *
             * A fixed half is what made this collide: on a 720 px screen
             * half the bar runs under the indicator block, so the clock had
             * nowhere to be that was not on top of something, and scaling
             * the interface up only moved the collision further left.
             */
            /*
             * On a phone it ends at the clock, or at the camera if that comes
             * first: when the clock has stepped to the right of the lens the
             * room up to the clock includes the lens, and the name was drawn
             * through it.
             */
            // Up to the clock, or the camera if that comes first (phone only).
            readonly property real naturalRight: {
                var right = phoneTweaksClock.x;
                var obstacles = ScreenShape.obstaclesInBand(statusBar.contentTop,
                                                            statusBar.contentHeight,
                                                            statusBar.shapeAngle);
                for (var i = 0; i < obstacles.length; i++) {
                    if (obstacles[i].x >= x && obstacles[i].x < right)
                        right = obstacles[i].x;
                }
                return right - Units.gu(0.5);
            }
            width: Settings.tabletUi ? (background.width / 2) - Units.gu(3)
                 : Math.max(0, (statusBar.splitCarrier ? statusBar.splitCarrierRight
                                                       : naturalRight) - x)
            visible: !appMenu.visible

            LunaService {
                id: networkStatusQuery

                name: "com.webos.surfacemanager.cardshell"

                onInitialized: {
                    probeNetworkStatus()
                }

            }

            LunaService {
                id: simListQuery

                name: "com.webos.surfacemanager.cardshell"

                onInitialized: {
                    probeSimList()
                }
            }

            Text {
                id: carrierText
                objectName: "carrierText"
                anchors.fill: parent
                // Split over two rows, both names end at the same x.
                horizontalAlignment: statusBar.splitCarrier ? Text.AlignRight : Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
                color: "white"
                font.family: Settings.fontStatusBar
                font.pixelSize: parent.height
                font.bold: true
                // as the title's (AppMenu): webOS's 90% letter spacing
                font.letterSpacing: Settings.tabletUi ? -0.05 * parent.height : 0
                text: carrierName
                width: parent.width
                elide: Text.ElideRight

                Connections {
                    target: AppTweaks
                    function onEnableCustomCarrierStringValueChanged() {
                        updateCarrierString()
                    }
                    function onCustomCarrierStringValueChanged() {
                        updateCarrierString()
                    }
                    function updateCarrierString() {
                        // single place that decides what the carrier area shows
                        statusBar.updateCarrierName()
                    }
                }
            }
        }

        AppMenu {
            id: appMenu
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            // The app menu takes the carrier's place at the left end, so it has to
            // clear the same corner.
            anchors.leftMargin: statusBar.contentInsetLeft
            fontSize: statusBar.fontSize
            dockModeAppMenuTitle: statusBar.dockModeAppMenuTitle

            onDockModeMenuToggled: statusBar.dockModeMenuToggled()
        }

        Loader {
            id: notificationAreaInstance
            anchors.top: parent.top
            height: parent.height
            anchors.right: systemIndicators.left
            enabled: !statusBar.blackMode
            visible: !lockScreen.visible
            // see CardsArea's notificationAreaInstance
            active: NotificationLayout.atTop

            Component.onCompleted: {
                notificationAreaInstance.setSource("../Notifications/NotificationAreaTablet.qml",
                {
                    "windowManagerInstance": statusBar.windowManagerInstance,
                    "compositorInstance": statusBar.compositorInstance,
                    "mergedModel": Qt.binding(() => statusBar.notificationsModel),
                    // Bound, not copied: blackMode ends with First Use.
                    "blackMode": Qt.binding(() => statusBar.blackMode),
                });
            }
        }

        BorderImage {
            id: systemMenuOpenBg
            visible: Settings.tabletUi && systemMenu && systemMenu.visible && !systemMenu.centered && statusBar.state!=="dockmode"
            source: "../images/statusbar/status-bar-menu-dropdown-tab.png"
            anchors.top: parent.top
            anchors.bottom: parent.bottom

            width: parent.width-systemIndicators.x+19
            x: systemIndicatorsBoundingRect.x-9
            smooth: false
            border.left: 11
            border.right: 11
            border.top: 2
        }

        Item {
            id: systemIndicatorsBoundingRect
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            anchors.rightMargin: statusBar.contentInsetRight
            width: systemIndicators.width+2*systemIndicators.anchors.margins-systemIndicators.spacing
        }

        Row {
            id: systemIndicators
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            anchors.margins: Units.gu(1) / 2
            // anchors.margins already covers the right edge; the corner inset is
            // on top of it, so the icons clear the curve as well as the edge.
            // A tablet's ends 7 px after the menu arrow (LunaCE ARROW_SPACING).
            anchors.rightMargin: (Settings.tabletUi ? Units.gu(0.7) : Units.gu(1) / 2) + statusBar.contentInsetRight
            // webOS's ITEM_SPACING on a tablet
            spacing: Settings.tabletUi ? Units.gu(0.5) : Units.gu(1) / 2

            Image {
                id: statusBarSeparator
                source: "../images/statusbar/status-bar-separator.png"
                anchors.verticalCenter: parent.verticalCenter
                // The content band, not the bar: on a notched panel the bar is
                // taller than its contents and a full-height separator would
                // stick out of the top of them.
                height: statusBar.contentHeight
                width: 2
                mipmap: true
                opacity: Settings.tabletUi && !(systemMenu && systemMenu.visible)
                visible: statusBar.state!=="lockscreen"
            }

            SystemIndicators {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                spacing: parent.spacing
            }

            Loader {
                id: tabletTweaksClock
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                sourceComponent: Settings.tabletUi? tweaksClock : undefined;
                visible: statusBar.state!=="lockscreen"
            }

            // webOS keeps 7 px before the menu arrow (ARROW_SPACING), not the
            // row's 5: the box carries the other 2.
            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: systemMenuArrow.width + (Settings.tabletUi ? Units.gu(0.2) : 0)
                height: systemMenuArrow.height
                visible: !statusBar.blackMode && !(statusBar.state==="lockscreen")

                Image {
                    id: systemMenuArrow
                    source: "../images/statusbar/menu-arrow.png"
                    anchors.right: parent.right
                    height: Units.gu(2.6)
                    width: Units.gu(1.5)
                    mipmap: true
                }
            }
        }

        MouseArea {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            // Follow the icons in, so the tap target stays over them.
            anchors.rightMargin: statusBar.contentInsetRight
            width: systemIndicators.width
            onClicked: {
                if (systemMenu && !lockScreen.locked && !dockMode.visible && windowManagerInstance.state === "normal")
                    systemMenu.toggleState()
            }
        }

        Connections {
            target: lockScreen
            function onLockedChanged() {
                if (!systemMenu)
                    return;
                if (lockScreen.locked) {
                    systemMenu.visibleBeforeLock = systemMenu.isVisible();
                    systemMenu.visible = false;
                }
                else {
                    systemMenu.visible = systemMenu.visibleBeforeLock;
                }
            }
        }

        Connections {
            target: gestureHandlerInstance
            function onScreenEdgeFlickEdgeTop(timeout, pos) {
                if (!timeout && windowManagerInstance.gesturesEnabled === true) {
                    if (appMenu.contains(mapToItem(appMenu, pos.x, pos.y)))
                        appMenu.toggleState()
                    else if (!statusBar.blackMode && systemMenu) {
                        if (!Settings.tabletUi && systemMenuLoader.contains(mapToItem(systemMenuLoader, pos.x, systemMenuLoader.y)))
                            systemMenu.toggleState()
                        else if (Settings.tabletUi && systemIndicatorsBoundingRect.contains(mapToItem(systemIndicatorsBoundingRect, pos.x, pos.y)))
                            systemMenu.toggleState()
                        else if ((notificationAreaInstance.status === Loader.Ready) && notificationAreaInstance.item.boundingRect.contains(mapToItem(notificationAreaInstance.item.boundingRect, pos.x, pos.y)))
                            notificationAreaInstance.item.clicked()
                    }
                }
            }
        }

        Loader {
            id: systemMenuLoader
            anchors.top: parent.bottom
            enabled: !statusBar.blackMode
            // use item.width, not the Loader's own width, to keep the x
            // binding free of self-geometry (avoids a binding loop warning)
            x: !item ? 0
               : item.centered ? Math.round((parent.width - item.width) / 2)
                               : parent.width - item.width + item.edgeOffset
            source: AppTweaks.newDeviceMenuTweakValue ? "SystemMenu/NewDeviceMenu.qml" : "SystemMenu/SystemMenu.qml"

            // The room the menu has to fit in: from below the bar down to the
            // gesture area, or to the bottom of the (rotated) scene where there
            // is none. Both menus read it by name, as a Loader's properties are
            // in scope for what it loads.
            //
            // The gesture area is drawn in front of everything. Measured to the
            // bottom of the scene, the menu took the gesture area's strip as
            // room of its own: on a Pixel 3a an open Wi-Fi list made the menu
            // just short enough to "fit", so it did not scroll, and its last
            // entries sat under the strip where no finger could reach them.
            // A hidden area (under a fullscreen card) gives its room back, as
            // it does to everything else anchored to it.
            property real availableHeight: _menuBottom - statusBar.barHeight

            readonly property real _menuBottom: {
                if (!windowManagerInstance)
                    return orientationHelper.height;
                var gestureArea = windowManagerInstance.gestureAreaInstance;
                if (!gestureArea)
                    return windowManagerInstance.height;
                return gestureArea.visible ? gestureArea.y : gestureArea.y + gestureArea.height;
            }

            onLoaded: item.visible = false

            // Keep the focused application's keyboard while the menu is up.
            //
            // The menu is the shell's own QML, not a Wayland client, so opening it
            // takes Qt focus off the application's surface item - and the
            // compositor answers that by clearing the application's keyboard focus
            // (WebOSSurfaceItem::focusOutEvent). The client then blurs whatever
            // field it had focused and deactivates its text input, which is how
            // reaching the on-screen keyboard toggle managed to take away the very
            // field the toggle was supposed to put a keyboard up for.
            //
            // Set only for this menu. The lock screen and Just Type take Qt focus
            // because they want the keys themselves, and there the application
            // losing the keyboard is the point.
            Binding {
                target: compositor
                property: "keepInputActive"
                value: systemMenuLoader.item !== null && systemMenuLoader.item.visible
                when: compositor !== null
                restoreMode: Binding.RestoreBindingOrValue
            }

            Connections {
                target: systemMenuLoader.item
                function onCloseSystemMenu() {
                    systemMenu.flagMenuReset()
                    systemMenu.toggleState()
                }
                function onShowPowerMenu() {
                    statusBar.showPowerMenu();
                }
                // Both menu implementations only announce the request; the
                // radios are switched in one place, AirplaneModeService.
                function onAirplaneModeTriggered() {
                    airplaneModeService.toggle();
                }
            }
        }

        Timer {
                id: resubscribeTimer
                interval: 500
                repeat: false
                running: false
                onTriggered: {
                    probeNetworkStatus();
                }
            }
    }

    state: "default"

    states: [
        State {
            name: "hidden"
            PropertyChanges { target: statusBar; visible: false }
            PropertyChanges { target: appMenu; state: "hidden" }
        },
        State {
            name: "default"
            PropertyChanges { target: statusBar; visible: true }
            PropertyChanges { target: appMenu; state: "hidden" }
        },
        State {
            name: "dockmode"
            PropertyChanges { target: statusBar; visible: true }
            PropertyChanges { target: appMenu; state: "dockmode" }
        },
        State {
            name: "application-visible"
            PropertyChanges { target: statusBar; visible: true }
            PropertyChanges { target: appMenu; state: "appmenu" }
        },
        State {
            name: "launcher-visible"
            PropertyChanges { target: statusBar; visible: true }
            PropertyChanges { target: carrierText; text: "Launcher"}
            // Just Type is an application with a menu of its own
            PropertyChanges { target: appMenu; state: statusBar.justTypeLauncherActive ? "appmenu" : "hidden" }
        },
        State {
            name: "lockscreen"
            PropertyChanges { target: statusBar; visible: true }
            PropertyChanges { target: appMenu; state: "hidden" }
        }
    ]

    Connections {
        target: windowManagerInstance
        function onSwitchToLockscreen () {
            state = "lockscreen"
        }
        function onSwitchToDockMode () {
            state = "dockmode"
        }
        function onSwitchToMaximize (window) {
            state = "application-visible"
        }
        function onSwitchToFullscreen (window) {
            state = "hidden"
        }
        function onSwitchToCardView () {
            state = "default"
        }
        function onSwitchToLauncherView () {
            state = "launcher-visible"
            if (systemMenu && systemMenu.isVisible())
                systemMenu.toggleState()
        }
    }
}
