/*
 * Copyright (C) 2013-2015 Simon Busch <morphis@gravedo.de>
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

import QtQuick 2.0
import LunaNext.Common 0.1

import "../AppTweaks"

// What a card shows while its application is still starting: LunaSysMgr's
// CardLoading, the same in webOS 2.2.4 and 3.0.5 apart from the background.
//
// - The background is the application's splash background, stretched to the
//   card. Without one a phone had a plain grey gradient (2.2.4) and the
//   TouchPad had loading-bg.png (3.0.5), which also ignored splash
//   backgrounds: they were drawn for phone screens (EnableSplashBackgrounds
//   was false in luna-topaz.conf).
// - The icon is the appinfo's splashicon at SplashIconSize, or else the
//   launcher icon at one and a half times its size, no larger than that.
// - loading-glow.png sits behind the icon at its own size, 228 px to a
//   128 px SplashIconSize, and pulses: nothing for 900 ms, then in and out
//   over 1000 ms with 1000 ms between pulses.
// - It fades out over 300 ms, linearly, once the application's window is up.
//
// LunaSysMgr stepped the pulse at its lunaFPS, 20 on the Pre3; that was the
// hardware, so this one animates at the display's rate. Without animations
// (E Ink, or the tweak) there is no pulse and no fade, like LunaSysMgr with
// its cardLoadingAnimation setting off.
Item {
    id: splash

    // The launcher icon, and the appinfo's splashicon, which wins if it loads.
    property string appIcon: ""
    property string splashIcon: ""
    // An absolute path, as SAM's "splash" life event gives it.
    property string splashBackground: ""
    property bool tablet: Settings.tabletUi

    // "visible" shows it at once, "hidden" fades it out. The item's own
    // visible property is left to the user of the splash.
    state: "visible"
    readonly property bool showing: content.visible

    readonly property string _defaultAppIcon: Qt.resolvedUrl("../images/default-app-icon.png")
    readonly property bool _animate: !AppTweaks.disableAnimations
    property bool _splashIconFailed: false

    property bool _instant: false

    //! It is hidden, faded out or at once. showing goes false with any
    //! parent that is hidden, so this is what to go by.
    signal hidden()

    onSplashIconChanged: _splashIconFailed = false

    //! Hidden at once, without the fade.
    function hideNow() {
        _instant = true;
        state = "hidden";
        _instant = false;
        hidden();
    }

    states: [
        State {
            name: "visible"
            PropertyChanges { content.visible: true; content.opacity: 1 }
        },
        State {
            name: "hidden"
            PropertyChanges { content.visible: false; content.opacity: 0 }
        }
    ]

    transitions: [
        Transition {
            from: "visible"
            to: "hidden"
            enabled: !splash._instant
            SequentialAnimation {
                NumberAnimation {
                    target: content; property: "opacity"
                    duration: splash._animate ? 300 : 0
                    easing.type: Easing.Linear
                }
                PropertyAction { target: content; property: "visible" }
                ScriptAction { script: splash.hidden() }
            }
        }
    ]

    Item {
        id: content
        objectName: "splashContent"
        anchors.fill: parent

        // LunaSysMgr 2.2.4's gradient, for a card with no background image.
        Rectangle {
            anchors.fill: parent
            visible: background.status !== Image.Ready
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(123 / 255, 125 / 255, 127 / 255, 1) }
                GradientStop { position: 1.0; color: Qt.rgba(98 / 255, 100 / 255, 101 / 255, 1) }
            }
        }

        Image {
            id: background
            objectName: "splashBackground"
            anchors.fill: parent
            source: splash.tablet ? Qt.resolvedUrl("../images/loading-bg.png")
                                  : splash._url(splash.splashBackground)
            fillMode: splash.tablet ? Image.PreserveAspectCrop : Image.Stretch
        }

        Image {
            id: loadingGlow
            objectName: "splashGlow"
            anchors.centerIn: parent
            source: Qt.resolvedUrl("../images/loading-glow.png")
            width: Settings.splashIconSize * 228 / 128
            height: width
            opacity: 0
        }

        Image {
            id: icon
            objectName: "splashIcon"

            readonly property bool isSplashIcon: splash.splashIcon.length > 0 && !splash._splashIconFailed
            readonly property real launcherIconScale: Math.min(1.5,
                                                               Settings.splashIconSize / Math.max(1, sourceSize.width),
                                                               Settings.splashIconSize / Math.max(1, sourceSize.height))

            anchors.centerIn: parent
            source: isSplashIcon ? splash._url(splash.splashIcon)
                                 : (splash.appIcon.length > 0 ? splash._url(splash.appIcon) : splash._defaultAppIcon)
            fillMode: Image.PreserveAspectFit
            width: isSplashIcon ? Settings.splashIconSize : sourceSize.width * launcherIconScale
            height: isSplashIcon ? Settings.splashIconSize : sourceSize.height * launcherIconScale
            smooth: true

            onStatusChanged: {
                // Later: this runs while source is being set.
                if (status === Image.Error && isSplashIcon)
                    Qt.callLater(function() { splash._splashIconFailed = true; });
            }
        }

        SequentialAnimation {
            id: loadingAnimation
            // Not splash.visible: on a card the window is drawn through the
            // corner shader, with its own item hidden.
            running: splash._animate && splash.state === "visible"

            PropertyAction { target: loadingGlow; property: "opacity"; value: 0 }
            PauseAnimation { duration: 900 }
            SequentialAnimation {
                loops: Animation.Infinite
                NumberAnimation { target: loadingGlow; property: "opacity"; from: 0; to: 1; duration: 500; easing.type: Easing.Linear }
                NumberAnimation { target: loadingGlow; property: "opacity"; from: 1; to: 0; duration: 500; easing.type: Easing.Linear }
                PauseAnimation { duration: 1000 }
            }
        }
    }

    // Paths from appinfo and SAM are plain file paths.
    function _url(path) {
        if (!path || path.length === 0)
            return "";
        return path[0] === '/' ? "file://" + path : path;
    }
}
