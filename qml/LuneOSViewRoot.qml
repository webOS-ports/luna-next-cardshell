/*
 * Copyright (C) 2022 Christophe Chapuis <chris.chapuis@gmail.com>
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
import WebOSCompositorBase 1.0
import "Utils"

Item {
    // This item is surface-manager's viewsRoot. getForegroundAppInfo, and with
    // it SAM's foreground/background life status, comes from
    // Utils.foregroundList(viewsRoot.children), which looks for a child with
    // hasForegroundItem and currentItem - what each of webOS OSE's own views
    // provides. Without one the list stayed empty, and SAM kept every app
    // "launching" for as long as it ran.
    Item {
        id: foregroundView

        readonly property Item currentItem:
            mainShellLoader.item && mainShellLoader.item.appForegroundWindow
                ? mainShellLoader.item.appForegroundWindow : null
        readonly property bool hasForegroundItem: currentItem !== null

        // The appinfo.json of the application in front, which its card asked
        // for (CardWindowWrapper.appInfo); null while the shell's own UI is.
        // A window holds the stage only once it is wrapped (CardView), so
        // userData is there by the time currentItem names it.
        readonly property var appInfo: currentItem && currentItem.userData
                                       ? currentItem.userData.appInfo : null
    }

    OrientationHelper {
        id: orientationHelper
        automaticOrientation: false
        transitionEnabled: false
        // A PDK title draws its whole frame already turned the way it plays
        // and reads the accelerometer itself; webOS never turned one.
        appAngle: foregroundView.appInfo && foregroundView.appInfo.type === "pdk" ? 0 : -1

        Loader {
            id: mainShellLoader

            property string cardShellState: mainShellLoader.state

            anchors.fill: parent

            focus: true
            onSourceChanged: Keys.forwardTo = [ mainShellLoader.item ]
        }

        BootLoader {
            shellLoader: mainShellLoader

            anchors.fill: parent
            z: 1 // above the main shell
        }

        // Listens to powerd itself, so it covers every way the device can be
        // powered off, not just the shell's own power menu.
        ShutdownScreen {
            id: shutdownScreen

            anchors.fill: parent
            z: 2 // above the main shell and the boot screen
        }
    }

    // Where an under-display fingerprint sensor is, while it waits for a
    // finger. Outside the OrientationHelper: the sensor's location is in the
    // panel's natural orientation, whichever way the shell is turned. Above
    // everything, and it takes no input.
    FingerprintSensorMarker {
        anchors.fill: parent
        z: 1000
        hidden: mainShellLoader.item ? mainShellLoader.item.passcodeEntryShown === true : false
    }
}
