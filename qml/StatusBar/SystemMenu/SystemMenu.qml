/* @@@LICENSE
*
*      Copyright (c) 2009-2013 LG Electronics, Inc.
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
import QtQuick.Window 2.2
import LunaNext.Common 0.1
import LunaNext.Shell 0.1
import "../../Connectors"
import "../../Utils"

Item {
    id: systemMenu
    // The menu was a fixed gu(40) square. On a small panel (e.g. 480px wide)
    // that overflows the screen and hangs off both edges, since it is placed
    // at x = parent.width - width, so the width is clamped to the screen.
    //
    // The height is not capped at gu(40) any more: the entries add up to about
    // gu(48), so with that cap the menu scrolled on every device, however much
    // room there was below it. It now grows to fit its contents and only
    // scrolls when the space under the status bar runs out. That space is
    // availableHeight on the StatusBar's Loader, which knows the bar's height
    // and the rotated scene size; Screen.height is the unrotated panel and
    // would be wrong in landscape.
    //
    // webOS 3's menu is 300 px wide; on a phone the menu takes most of the screen.
    property int  preferredWidth: Settings.tabletUi ? WebOSPx.px(300) : Units.gu(40)
    property int  maxHeight: availableHeight - Units.gu(1)
    property int  headerIdent: Units.gu (1.4) 
    property int  subItemIdent: Units.gu (1.6) 
    property int  dividerWidthOffset: Units.gu(0.7)
    property int  itemIdent:     subItemIdent + headerIdent
    property int  edgeOffset: Units.gu(1.1)
    property bool flickableOverride: false

    // interface bits shared with NewDeviceMenu, used by the StatusBar
    // to position the menu and restore it after the lockscreen
    property bool centered: false
    property bool visibleBeforeLock: false

    // Follows the shared AirplaneModeService: while it is switching the radios
    // the per-radio entries below go insensitive, the way webOS did it.
    readonly property bool airplaneModeInProgress: airplaneModeService.inProgress

    // Collapse the per-radio submenus as soon as a transition starts, so that
    // none of them is left open showing state that is about to disappear.
    Connections {
        target: airplaneModeService
        function onInProgressChanged() {
            if (!airplaneModeService.inProgress)
                return;

            sim.close();
            wifi.close();
            vpn.close();
            bluetooth.close();
        }
    }

    KeyboardService {
        id: keyboardServiceConnector
    }

    TelephonyService {
        id: telephonyServiceConnector
    }

    TorchService {
        id: torchServiceConnector
    }

    HotspotService {
        id: hotspotServiceConnector

        // No name or password yet: Settings is where they are set.
        onSetupNeeded: launcherInstance.launchApplication("org.webosports.app.settings.tethering", {})
    }

    width: Math.min(preferredWidth, Screen.width - Units.gu(2))
    // No taller than what is drawn, so the empty space under a short menu is
    // not counted as part of it when a tap decides whether to close it.
    height: Math.min(maxHeight, mainMenu.height + clipRect.anchors.topMargin + clipRect.anchors.bottomMargin)
    state: "hidden"

    function isVisible() {
        return state === "visible";
    }

    function toggleState() {
        if (state === "hidden")
            state = "visible";
        else if (state === "visible")
            state = "hidden";
    }

    // ------------------------------------------------------------
    // External interface to the System Menu is defined here:


    // ---- Signals ----
    signal showPowerMenu()
    signal closeSystemMenu()
    signal airplaneModeTriggered()
    signal rotationLockTriggered(bool isLocked)
    signal muteToggleTriggered(bool isMuted)

    function setRotationLockText(newText, showLocked) {
        if(!rotation.delayUpdate) {
            rotation.modeText      = newText;
            rotation.locked        = showLocked;
        } else {
            rotation.newText       = newText;
            rotation.newLockStatus = showLocked;
        }
    }

    function setMuteControlText(newText, showMuteOn) {
        if(!muteControl.delayUpdate) {
            muteControl.muteText      = newText;
            muteControl.mute          = showMuteOn;
        } else {
            muteControl.newText       = newText;
            muteControl.newMuteStatus = showMuteOn;
        }
    }

    /*
     * Kept for interface compatibility with NewDeviceMenu and with anything
     * still calling it: the airplane entry is driven by bindings onto
     * AirplaneModeService now, so there is nothing left to push in here.
     */
    function setAirplaneModeStatus(newText, state) { }

    function updateChangedFields() {
        if(rotation.delayUpdate) {
            rotation.delayUpdate   = false;
            rotation.modeText      = rotation.newText;
            rotation.locked        = rotation.newLockStatus;
        }

        if(muteControl.delayUpdate) {
            muteControl.delayUpdate   = false;
            muteControl.muteText      = muteControl.newText;
            muteControl.mute          = muteControl.newMuteStatus;
        }
    }

    // ------------------------------------------------------------


    ArtBorderImage {
        source: Qt.resolvedUrl("../../images/menu-dropdown-bg.png")
        width: parent.width;
        height: Math.min(systemMenu.height,  (mainMenu.height + clipRect.anchors.topMargin + clipRect.anchors.bottomMargin));
        border { left: 30; top: 10; right: 30; bottom: 30 }
    }

    Rectangle { // clipping rect inside the menu border
        id: clipRect
        anchors.fill: parent
        color: "transparent"
        clip: true
        anchors.leftMargin: Units.gu(0.7) 
        anchors.topMargin: 0
        anchors.bottomMargin: WebOSPx.px(14)
        anchors.rightMargin: Units.gu(0.7) 

        Flickable {
            id: flickableArea
            width: mainMenu.width;
            height: Math.min(systemMenu.height - clipRect.anchors.topMargin - clipRect.anchors.bottomMargin, mainMenu.height);
            contentWidth: mainMenu.width; contentHeight: mainMenu.height;
            interactive: !flickableOverride

            NumberAnimation on contentItem.y {
                id: viewAnimation;
                duration: 200;
                easing.type: Easing.InOutQuad
            }


            Column {
                id: mainMenu
                spacing: 0
                width: clipRect.width

                DateElement {
                    id: date
                    menuPosition: 1; // top
                    ident: headerIdent;
                }

                MenuDivider {widthOffset: dividerWidthOffset}

                BatteryElement {
                    id: battery
                    ident: headerIdent;
                }

                MenuDivider {
                    widthOffset: dividerWidthOffset
                    visible: battery.visible
                }

                BrightnessElement {
                    id: brightness
                    visible: Settings.hasBrightnessControl
                    margin: Units.gu(0.5); 
                    onFlickOverride: function(override) {
                        flickableOverride = override;
                    }
                }

                MenuDivider {
                    visible: brightness.visible
                    widthOffset: dividerWidthOffset
                }

                VolumeElement {
                    id: volume
                    visible: !Settings.hasVolumeButton
                    margin: Units.gu(0.5);
                    onFlickOverride: function(override) {
                        flickableOverride = override;
                    }
                }

                MenuDivider {
                    visible: volume.visible
                    widthOffset: dividerWidthOffset
                }

                SimElement {
                    id: sim
                    objectName: "simMenu"
                    ident: headerIdent;
                    internalIdent: subItemIdent;
                    active: !airplaneModeInProgress;
                    maxViewHeight : maxHeight - clipRect.anchors.topMargin - clipRect.anchors.bottomMargin;

                    telephonyService: telephonyServiceConnector

                    onMenuCloseRequest: function(delayMs) {
                        closeMenuTimer.interval = delayMs;
                        closeMenuTimer.start();
                    }

                    onRequestViewAdjustment: function(offset) {
                        viewAnimation.to = flickableArea.contentItem.y - offset;
                        viewAnimation.start();
                    }
                }

                MenuDivider {visible: sim.visible; widthOffset: dividerWidthOffset}

                WiFiElement {
                    id: wifi
                    objectName: "wifiMenu"
                    visible: true
                    ident: headerIdent;
                    internalIdent: subItemIdent;
                    active: !airplaneModeInProgress;
                    maxViewHeight : maxHeight - clipRect.anchors.topMargin - clipRect.anchors.bottomMargin;

                    onPrefsTriggered: {
                        launcherInstance.launchApplication("org.webosports.app.settings.wifi",{});
                    }

                    onUserInputRequested: function(servicePath) {
                        var target = {};
                        target["servicePath"] = servicePath;
                        launcherInstance.launchApplication("org.webosports.app.settings.wifi",{"target":target});
                    }

                    onDetailsRequested: function(servicePath) {
                        launcherInstance.launchApplication("org.webosports.app.settings.wifi",
                                                           {"target": {"servicePath": servicePath, "view": "details"}});
                    }

                    onMenuCloseRequest: function(delayMs) {
                        closeMenuTimer.interval = delayMs;
                        closeMenuTimer.start();
                    }

                    onRequestViewAdjustment: function(offset) {
                        // this is not working correctly in QML right now.
                        viewAnimation.to = flickableArea.contentItem.y - offset;
                        viewAnimation.start();
                    }
                }

                MenuDivider {visible: wifi.visible; widthOffset: dividerWidthOffset}

                // Under Wi-Fi: it is that radio's, and needs it on.
                HotspotElement {
                    id: hotspot
                    visible: hotspotServiceConnector.available
                    ident: headerIdent
                    on: hotspotServiceConnector.on

                    onAction: {
                        hotspotServiceConnector.toggle();

                        closeMenuTimer.interval = 250;
                        closeMenuTimer.start();
                    }
                }

                MenuDivider {visible: hotspot.visible; widthOffset: dividerWidthOffset}

                VpnElement {
                    id: vpn
                    objectName: "vpnMenu"
                    visible: false
                    ident:         headerIdent;
                    internalIdent: subItemIdent;
                    active: !airplaneModeInProgress;
                    maxViewHeight : maxHeight - clipRect.anchors.topMargin - clipRect.anchors.bottomMargin;

                    onMenuCloseRequest: function(delayMs) {
                        closeMenuTimer.interval = delayMs;
                        closeMenuTimer.start();
                    }

                    onRequestViewAdjustment: function(offset) {
                        // this is not working correctly in QML right now.
//                        viewAnimation.to = flickableArea.contentItem.y - offset;
//                        viewAnimation.start();
                    }
                }

                MenuDivider {visible: vpn.visible; widthOffset: dividerWidthOffset}

                BluetoothElement {
                    id: bluetooth
                    objectName: "bluetoothMenu"
                    visible: true
                    ident:         headerIdent;
                    internalIdent: subItemIdent;
                    active: !airplaneModeInProgress;
                    maxViewHeight : maxHeight - clipRect.anchors.topMargin - clipRect.anchors.bottomMargin;

                    onPrefsTriggered: {
                        launcherInstance.launchApplication("org.webosports.app.settings.bluetooth",{});
                    }

                    onMenuCloseRequest: function(delayMs) {
                        closeMenuTimer.interval = delayMs;
                        closeMenuTimer.start();
                    }

                    onRequestViewAdjustment: function(offset) {
                        // this is not working correctly in QML right now.
//                        viewAnimation.to = flickableArea.contentItem.y - offset;
//                        viewAnimation.start();
                    }
                }

                MenuDivider {visible: bluetooth.visible; widthOffset: dividerWidthOffset}

                AirplaneModeElement {
                    id: airplane
                    visible:    true
                    ident:      headerIdent;
                    objectName: "airplaneMode"
                    selectable: !airplaneModeInProgress;

                    // The label and the icon follow whatever the radios are
                    // actually doing, including a change made from elsewhere.
                    modeText:    airplaneModeService.modeText
                    airplaneOn:  airplaneModeService.active

                    onAction: {
                        airplaneModeTriggered()

                        closeMenuTimer.interval = 250;
                        closeMenuTimer.start();
                    }
                }

                MenuDivider {visible: airplane.visible; widthOffset: dividerWidthOffset}

                RotationLockElement {
                    id: rotation
                    visible: true
                    ident:         headerIdent;

                    Component.onCompleted: {rotation.locked = preferences.rotationLock;}

                    Connections {
                        target: preferences

                        function onRotationLockAngleChanged() {
                            if (preferences.rotationLock) {
                                setRotationLockText("Turn off Rotation Lock", true);
                                orientationHelper.__lockedRotationAngle = preferences.rotationLockAngle;
                            } else {
                                setRotationLockText("Turn on Rotation Lock", false);
                            }
                        }
                    }

                    onAction: {
                        if (rotation.delayUpdate)
                            return;
                        rotation.delayUpdate = true;

                        if (rotation.locked) {
                            preferences.rotationLockAngle = preferences.rotationInvalid;
                        } else {
                            preferences.rotationLockAngle = orientationHelper.orientationAngle;
                        }

                        rotationLockTriggered(rotation.locked)

                        closeMenuTimer.interval = 250;
                        closeMenuTimer.start();
                    }
                }

                MenuDivider {visible: rotation.visible; widthOffset: dividerWidthOffset}

                FlashlightElement {
                    id: flashlight
                    visible: torchServiceConnector.available
                    ident: headerIdent
                    on: torchServiceConnector.on

                    onAction: {
                        torchServiceConnector.toggle();

                        closeMenuTimer.interval = 250;
                        closeMenuTimer.start();
                    }
                }

                MenuDivider {visible: flashlight.visible; widthOffset: dividerWidthOffset}

                // Only where it means something: without a physical keyboard the
                // on-screen one is already there and this would do nothing.
                OnScreenKeyboardElement {
                    id: onScreenKeyboard
                    // Also while the override is on, belt and braces: an entry
                    // that vanishes the moment it is used leaves no way back.
                    visible: keyboardServiceConnector.hardwareKeyboardPresent
                             || keyboardServiceConnector.onScreenKeyboardForced
                    ident: headerIdent
                    forced: keyboardServiceConnector.onScreenKeyboardForced

                    onAction: {
                        keyboardServiceConnector.setOnScreenKeyboardForced(
                            !keyboardServiceConnector.onScreenKeyboardForced);

                        closeMenuTimer.interval = 250;
                        closeMenuTimer.start();
                    }
                }

                MenuDivider {visible: onScreenKeyboard.visible; widthOffset: dividerWidthOffset}

                MuteElement {
                    id: muteControl
                    visible: true
                    menuPosition: 2;
                    ident:         headerIdent;

                    Component.onCompleted: {muteControl.mute = preferences.muteSound;}

                    Connections {
                        target: preferences

                        function onMuteSoundChanged() {
                            if (!preferences.muteSound) {
                                setMuteControlText("Mute Sound", false);
                                volumeControl.setMute(false);
                            } else {
                                setMuteControlText("Unmute Sound", true);
                                volumeControl.setMute(true);
                            }
                        }
                    }

                    onAction: {
                        if (muteControl.delayUpdate)
                            return;
                        muteControl.delayUpdate = true;

                        if (muteControl.mute) {
                            preferences.muteSound = false;
                        } else {
                            preferences.muteSound = true;
                        }

                        muteToggleTriggered(muteControl.mute)

                        closeMenuTimer.interval = 250;
                        closeMenuTimer.start();
                    }
                }

                MenuDivider {
                    visible: !Settings.hasPowerButton
                }

                PowerElement {
                    id: power
                    visible: !Settings.hasPowerButton
                    menuPosition: 3
                    ident: headerIdent

                    onAction: {
                        showPowerMenu();
                    }
                }

            }

        }
    }

    Item {
        id: maskTop
        z:10
        // 10 + 10 -- transparent pixels on left and right side of image
        // + 2 -- minimal offset(like on legacy)
        width: parent.width - WebOSPx.px(22)
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        opacity: !flickableArea.atYBeginning ? 1.0 : 0.0

        ArtBorderImage {
            width: parent.width
            height: Units.gu(3)
            source: Qt.resolvedUrl("../../images/menu-dropdown-scrollfade-top.png")
            border { left: 20; top: 0; right: 20; bottom: 0 }
        }

        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            y:0
            width: Units.gu(2.1)
            height: Units.gu(2.1)
            source: "../../images/menu-arrow-up.png"
        }

        Behavior on opacity { NumberAnimation{ duration: 70} }
    }

    Item {
        id: maskBottom
        z:10
        // 10 + 10 -- transparent pixels on left and right side of image
        // + 2 -- minimal offset(like on legacy)
        width: parent.width - WebOSPx.px(22)
        anchors.horizontalCenter: parent.horizontalCenter
        y: flickableArea.height - scrollfadeBottom.height + 1
        opacity: !flickableArea.atYEnd ? 1.0 : 0.0

        ArtBorderImage {
            id: scrollfadeBottom
            width: parent.width
            height: Units.gu(3)
            source: Qt.resolvedUrl("../../images/menu-dropdown-scrollfade-bottom.png")
            border { left: 20; top: 0; right: 20; bottom: 0 }
        }

        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Units.gu(0.9)
            width: Units.gu(2.1)
            height: Units.gu(2.1)
            source: "../../images/menu-arrow-down.png"
        }

        Behavior on opacity { NumberAnimation{ duration: 70} }
    }

    // A tap outside the menu closes it through StatusBar's systemMenuDismissArea.
    // An InverseMouseArea here never received those presses on Qt 6, and
    // would close the menu a second time - reopening it - if it ever did.

    Timer{
        id      : closeMenuTimer
        repeat  : false;
        running : false;

        onTriggered: closeSystemMenu()
    }


    property bool resetWhenInvisible: false;

    onVisibleChanged: {
        if(resetWhenInvisible) {
            resetMenu();
            resetWhenInvisible = false;
        }

        if(!visible) {
            updateChangedFields();
        }
    }

    function flagMenuReset() {
        resetWhenInvisible = true;
    }

    function resetMenu () {
        sim.close();
        wifi.close();
        bluetooth.close();
        vpn.close();
    }

    states: [
        State { name: "hidden" },
        State { name: "visible" }
    ]

    transitions: [
        Transition {
            from: "hidden"
            to: "visible"
            SequentialAnimation {
                // Opened again while it still fades out, it goes on from there
                ScriptAction { script: { if (!systemMenu.visible) systemMenu.opacity = 0; systemMenu.visible = true; } }
                NumberAnimation { target: systemMenu; property: "opacity"; to: 1; duration: 300 }
            }
        },
        Transition {
            from: "visible"
            to: "hidden"
            // One after the other: side by side, the menu was gone at once
            SequentialAnimation {
                NumberAnimation { target: systemMenu; property: "opacity"; to: 0; duration: 300 }
                ScriptAction { script: systemMenu.visible = false }
            }
        }
    ]
}
