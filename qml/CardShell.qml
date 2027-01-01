/*
 * Copyright (C) 2013 Simon Busch <morphis@gravedo.de>
 * Copyright (C) 2013 Christophe Chapuis <chris.chapuis@gmail.com>
 * Copyright (C) 2015 Alan Stice <alan@alanstice.com>
 * Copyright (C) 2015 Herman van Hazendonk <github.com@herrie.org> 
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
import QtQuick.Window 2.2 as QtWindow
import LuneOS.Components 1.0
import LunaNext.Common 0.1
import LunaNext.Shell 0.1
import WebOSCompositorBase 1.0

import "CardView"
import "StatusBar"
import "LaunchBar"
import "WindowManager"
import "LunaSysAPI"
import "Utils"
import "Notifications"
import "Connectors"
import "AppTweaks"
import "DockMode"

Rectangle {
    id: root

    color: "black"
    state: cardShellState // inherited from the main shell Loader

    // For LuneOSViewRoot, which reports it to SAM.
    readonly property Item appForegroundWindow: cardsArea.appForegroundWindow
    // For the fingerprint sensor marker, which keeps off the passcode entry.
    readonly property bool passcodeEntryShown: cardsArea.passcodeEntryShown

    Preferences {
        id: preferences
    }

    // Shared by the status bar indicator and by both system menu
    // implementations, so that exactly one object applies airplane mode.
    AirplaneModeService {
        id: airplaneModeService
    }

    Loader {
        id: reticleItem
        // Tweaks > Luna > UI, "Visual support for tap ripple": bound, so the
        // saved value applies at start-up and every change after it. A
        // Connections handler calling the Loader's own function unqualified
        // threw a ReferenceError under Qt 6, so turning it off did nothing.
        readonly property bool showReticle: AppTweaks.showTapRippleTweakValue !== false
        onShowReticleChanged: console.log("INFO: Tap ripple " + (showReticle ? "enabled" : "disabled"));

        source: Settings.showReticle && showReticle ? "Utils/ReticleItem.qml" : ""
        z: 1000
    }

    DeviceKeyHandler {
        property Item gestureItem: cardsArea.state==="normal"? cardsArea.gestureAreaInstance : null;

        onHomePressed: {
            console.log("Key: Home");
            if (gestureItem !== null)
                gestureItem.tapGesture();
        }
        onEndPressed: {
            console.log("Key: End");
            if (gestureItem !== null)
                gestureItem.swipeUpGesture(0);
        }
        onEscapePressed: {
            console.log("Key: Escape");
            if (gestureItem !== null)
                cardsArea.backHandler(0);
        }
        onF6Pressed: {
            console.log("Key: F6");
            orientationHelper.setOrientation(0);
        }
        onF7Pressed: {
            console.log("Key: F7");
            orientationHelper.setOrientation(180);
        }
        onF8Pressed: {
            console.log("Key: F8");
            orientationHelper.setOrientation(270);
        }
        onF9Pressed: {
            console.log("Key: F9");
            orientationHelper.setOrientation(90);
        }
    }

    GestureHandler {
        id: gestureHandler
        fingerSize: Units.gu(5)
        minimalFlickLength: Units.gu(10)
        timeout: 2000
        // The recognizer (LunaNext.Shell GestureHandler) classifies screen-edge
        // flicks from touchPoint.screenPos(), a position in the window's own
        // unrotated space, against this item's width and height. Under a
        // compositor output rotation (compositorWindow.outputRotation, the "r"
        // of compositorGeometry - the Pixel Tablet is a 1600x2560 panel shown
        // r270) the scene is 2560x1600 while the window stays 1600x2560, so
        // sized from orientationHelper the bottom edge sat 960 px off the panel
        // and no bottom-edge flick was ever recognized: the gesture area was
        // dead in landscape. Size from the window, the space the raw positions
        // are in; the mapped position below is then classified against the
        // scene, which is orientationHelper's space.
        // Through the qualified import: under this file's "import QtQuick 2.0"
        // a plain Window.width/height reads as undefined, the handler stayed
        // 0x0 and every touch counted as a screen-edge touch.
        height: QtWindow.Window.height
        width: QtWindow.Window.width

        signal screenEdgeFlickEdgeLeft(bool timeout,point pos)
        signal screenEdgeFlickEdgeRight(bool timeout, point pos)
        signal screenEdgeFlickEdgeTop(bool timeout,point pos)
        signal screenEdgeFlickEdgeBottom(bool timeout, point pos)

        // The touchEnd event can get lost (e.g. when the touch sequence is
        // canceled or grabbed elsewhere), which would leave rotation locked
        // until the next tap; release the lock after a sane gesture duration.
        Timer {
            id: rotationLockFailsafe
            interval: 5000
            onTriggered: orientationHelper.setLocked(false);
        }
        onTouchBegin: { orientationHelper.setLocked(true); rotationLockFailsafe.restart(); }
        onTouchEnd: { orientationHelper.setLocked(false); rotationLockFailsafe.stop(); }
        onGestureEvent: (gestureType, pos, timeout) => {
            var screenPos = orientationHelper.convertRawPos(pos);

            switch (gestureType) {
            case GestureHandler.TapGesture:
                if (reticleItem.status === Loader.Ready)
                    reticleItem.item.startAt(screenPos);
                break;
            case GestureHandler.ScreenEdgeFlickGesture:
                if (screenPos.y < fingerSize) {
                    screenEdgeFlickEdgeTop(timeout, screenPos);
                } else if (screenPos.y > orientationHelper.height - fingerSize) {
                    screenEdgeFlickEdgeBottom(timeout, screenPos);
                } else if (screenPos.x < fingerSize) {
                    screenEdgeFlickEdgeLeft(timeout, screenPos);
                } else if (screenPos.x > orientationHelper.width - fingerSize) {
                    screenEdgeFlickEdgeRight(timeout, screenPos);
                }
                break;
            }
        }
    }

    VolumeControlAlert {
        id: volumeControlAlert
        z: 900
    }

    KillSwitchAlert {
        id: killSwitchAlert
        z: 900
    }

    /*
     * The shell-wide switch state, so the flash happens once no matter how
     * many status bars or menus are listening. SystemIndicators has its own
     * instance for drawing icons; this one exists for the alert.
     */
    KillSwitchService {
        id: shellKillSwitchService

        onSwitchChanged: (id, state) => killSwitchAlert.showSwitch(id, state)
    }

    AudioOutputAlert {
        id: audioOutputAlert
        z: 900
    }

    /* Shell-wide, like shellKillSwitchService: one flash per change however
     * many status bars are drawing the headphone icon. */
    AudioOutputService {
        id: shellAudioOutputService

        onOutputChanged: (kind, connected) => audioOutputAlert.showOutput(kind, connected)
    }

    /* The three alerts above all sit in the middle of the screen: the newest
     * replaces the one showing, as LunaSysMgr's single alert window did. */
    CentreAlertSlot {
        alerts: [volumeControlAlert, audioOutputAlert, killSwitchAlert]
    }

    /* "Allow USB debugging?" for a computer adbd does not know yet: over the
     * alerts, since it waits on the user and refuses once it times out. */
    UsbDebuggingPromptArea {
        id: usbDebuggingPrompt
        z: 950
    }

    /* A pairing a Bluetooth device starts, whatever app is open: see
     * BluetoothPairingPromptArea. Waits on the user, as the prompt above. */
    BluetoothPairingPromptArea {
        id: bluetoothPairingPrompt
        z: 950
    }

    /* A file a Bluetooth device sends: see BluetoothTransferPromptArea. */
    BluetoothTransferPromptArea {
        id: bluetoothTransferPrompt
        z: 950
    }

    /* A SIM taken out where a new one needs a restart: see SimRestartPromptArea. */
    SimRestartPromptArea {
        id: simRestartPrompt
        z: 950
    }

    /* Over everything, the lock screen included: see CellBroadcastAlert. */
    CellBroadcastAlert {
        id: cellBroadcastAlert
        z: 950
        anchors.fill: parent

        inCall: shellAudioOutputService.inCall
        headphones: shellAudioOutputService.headset || shellAudioOutputService.bluetoothAudio

        onAcknowledged: (recordId) => cellBroadcastService.acknowledge(recordId)
    }

    CellBroadcastService {
        id: cellBroadcastService
        onWarningReceived: (text, soundFile, throughMute, recordId, title) =>
            cellBroadcastAlert.show(text, soundFile, throughMute, recordId, title)
    }

    PowerMenu {
        id: powerMenuAlert
        z: 800

        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Units.gu(5)
        anchors.rightMargin: Units.gu(1)

        width: parent.width * 0.6
    }

    // Typing has to keep the screen awake. luna-displaymanager only ever hears
    // about touch and the power key, so without this the display dims and blanks
    // mid-sentence on a device with a physical keyboard.
    KeyboardActivity {
        id: keyboardActivity
        onTyped: cardsArea.closeEditPill()
        arrowKeysWanted: hardwareKeyboardStatus.hardwareKeyboardPresent
    }

    // The hardware call keys - answer, menu, back, hangup - which reach the
    // compositor as ordinary Qt keys and until now had nothing to act on them.
    // Which key means what is a per-device question, so the connector decides
    // that; the launcher is wired here because it is private to CardsArea.
    //
    // Back, Home and Menu are also an Android phone's capacitive keys, so by
    // default they act only where there is a hardware keyboard.
    HardwareKeys {
        id: hardwareKeys

        navigationKeysEnabled: AppTweaks.hardwareNavigationKeysTweakValue === "on" ||
                               (AppTweaks.hardwareNavigationKeysTweakValue !== "off" &&
                                hardwareKeyboardStatus.hardwareKeyboardPresent)

        inCall: shellAudioOutputService.inCall

        // Settings > Buttons: what the keys the device offers do.
        userActions: typeof AppTweaks.hardwareKeyActionsTweakValue === "string" ?
                         AppTweaks.hardwareKeyActionsTweakValue : ""

        onLauncherToggleRequested: cardsArea.toggleLauncher()
        onHomeRequested: cardsArea.goHome()
        onAppLaunchRequested: (appId) => cardsArea.expectLaunch(appId)
    }

    KeyboardService {
        id: hardwareKeyboardStatus
    }

    // A trackpad is an arrow-key device, and applications were written to be
    // dragged rather than arrowed at, so inside one the arrows become a finger.
    // Only there: in the shell's own UI they already mean something.
    TrackpadScroll {
        id: trackpadScroll

        active: cardsArea.applicationForeground
        windowInFront: cardsArea.foregroundWindow
        arrowKeysWanted: hardwareKeyboardStatus.hardwareKeyboardPresent
    }

    // E Ink refresh control (MP01): the connector feeds screen activity to the
    // service and relays its key; the menu is what a long press of that key
    // opens. Both are inert on a device without the service.
    EinkRefresh {
        id: einkRefresh
        onMenuRequested: einkRefreshMenu.show()
    }

    // An E Ink panel flashes for every large greyscale update, so the shell's
    // animations - each a run of such updates - are cut to instant changes on
    // one. The flag lives in AppTweaks so the animation sites need no idea of
    // where it comes from, and so a user can set it on any device.
    Binding {
        target: AppTweaks
        property: "einkPanel"
        value: einkRefresh.available
    }

    // Centred, unlike the power menu: it is opened by a hardware key, not by a
    // tap in the status bar's corner, so there is no corner to hang it off.
    EinkRefreshMenu {
        id: einkRefreshMenu
        eink: einkRefresh
        z: 800

        anchors.centerIn: parent

        width: parent.width * 0.6
    }

    /*
     * The glance, while the display is off and the display manager keeps the
     * panel lit for it: over everything, the lock screen, the application
     * windows and the alerts above included, since the panel shows nothing
     * else then. Inert on a device that never has one: see GlanceView.
     */
    GlanceView {
        id: glanceView
        anchors.fill: parent
        z: 1100

        notificationsModel: cardsArea.mergedNotificationsModel
    }

    CardsArea {
        id: cardsArea
        anchors.fill: parent

        state: root.state
        gestureHandlerInstance: gestureHandler

        onShowPowerMenu: {
            powerMenuAlert.showPowerMenu();
        }
    }
}
