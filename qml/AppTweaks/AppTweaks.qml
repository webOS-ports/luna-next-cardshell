/*
 * Copyright (C) 2014 Christophe Chapuis <chris.chapuis@gmail.com>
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

pragma Singleton

import QtQuick 2.0
import LuneOS.Components 1.0

Item {
    id: appTweaks

    // common property values
    property string owner: "luna-next-cardshell"
    property string serviceName: "com.webos.surfacemanager.cardshell"

    // aliases for each tweak
    property alias dateTimeTweakValue: dateTimeTweak.value
    property alias dragNDropTweakValue: dragNDropTweak.value
    property alias pullDownClosesCardTweakValue: pullDownClosesCardTweak.value
    property alias gestureAreaTweakValue: gestureAreaTweak.value
    property alias circleSearchTweakValue: circleSearchTweak.value
    property alias showTapRippleTweakValue: showTapRippleTweak.value
    property alias batteryIndicatorTypeValue: batteryIndicatorType.value
    property alias batteryPercentageColorOptionsValue: batteryPercentageColorOptions.value
    property alias enableCustomCarrierStringValue: enableCustomCarrierString.value
    property alias customCarrierStringValue: customCarrierString.value
    property alias tabTitleCaseTweakValue: tabTitleCaseTweak.value
    property alias tabIndicatorNumberTweakValue: tabIndicatorNumberTweak.value
    property alias androidTabTweakValue: androidTabTweak.value
    property alias newDeviceMenuTweakValue: newDeviceMenuTweak.value
    property alias disableAnimationsTweakValue: disableAnimationsTweak.value
    property alias hardwareNavigationKeysTweakValue: hardwareNavigationKeysTweak.value
    property alias hardwareKeyActionsTweakValue: hardwareKeyActionsTweak.value
    property alias waveLauncherTweakValue: waveLauncherTweak.value

    // Set by CardShell when org.webosports.service.eink reports an E Ink
    // panel. Such a panel flashes for every large greyscale update, and a
    // shell animation is a run of them, so animations are off there whether
    // or not the user asked - the tweak is for everyone else.
    property bool einkPanel: false
    readonly property bool disableAnimations: einkPanel || disableAnimationsTweakValue === true

    //// tweak definitions

    // CardShell
    Tweak {
        id: disableAnimationsTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "disableAnimations"
        defaultValue: false
    }
    // "auto": Back, Home and Menu keys act only with a hardware keyboard
    // present, because on a phone without one they are the unlit capacitive
    // keys LuneOS never used. "on" and "off" say so regardless.
    Tweak {
        id: hardwareNavigationKeysTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "hardwareNavigationKeys"
        defaultValue: "auto"
    }
    // The user's choices for the keys the device offers (Settings > Buttons),
    // as JSON: {"Key_Launch2": {"press": "none", "hold": "app.camera"}}.
    Tweak {
        id: hardwareKeyActionsTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "hardwareKeyActions"
        defaultValue: ""
    }
    Tweak {
        id: showTapRippleTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "tapRippleSupport"
        defaultValue: true
    }

    // The wave launcher: on a phone webOS 2.2.4's, a swipe up out of the
    // gesture area held there (QuickLaunchStache); on a tablet LunaCE's, a
    // finger drawn up along the left or right edge (QuickLaunchWave,
    // EdgeSwipeUp). On; LunaCE had its own opt-in.
    Tweak {
        id: waveLauncherTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "waveLauncher"
        defaultValue: true
    }

    // CardGroupListView
    Tweak {
        id: dragNDropTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "stackedCardSupport"
        defaultValue: true
    }
    // CardGroupDelegate: a card pulled down and let go is thrown away, as
    // LunaSysMgr did it, instead of opened. Off until the user asks for it.
    Tweak {
        id: pullDownClosesCardTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "pullDownClosesCard"
        defaultValue: false
    }

    // CardsArea
    Tweak {
        id: gestureAreaTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "showGestureArea"
        defaultValue: true
    }
    // Circle Search (long press on the gesture area) is opt-in: off until the
    // user turns it on in Tweaks, so the long press keeps its old no-op meaning
    // for everyone who has not asked for the feature.
    Tweak {
        id: circleSearchTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "enableCircleSearch"
        defaultValue: false
    }

    // StatusBar
    Tweak {
        id: dateTimeTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "showDateTime"
        defaultValue: "timeOnly"
    }
    Tweak {
        id: batteryIndicatorType
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "showBatteryPercentage"
        defaultValue: "iconOnly"
    }
    Tweak {
        id: batteryPercentageColorOptions
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "batteryPercentageColor"
        defaultValue: String("white"); // without this cast, it would become a "color" type
    }
    Tweak {
        id: newDeviceMenuTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "useNewDeviceMenu"
        defaultValue: false
    }
    Tweak {
        id: enableCustomCarrierString
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "useCustomCarrierString"
        defaultValue: "false"
    }
    Tweak {
        id: customCarrierString
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "carrierString"
        defaultValue: "Custom Carrier String"
    }

    // FullLauncher
    Tweak {
        id: tabTitleCaseTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "tabTitleCase"
        defaultValue: "upperCase" // as webOS showed them
    }
    Tweak {
        id: tabIndicatorNumberTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "tabIndicatorNumber"
        defaultValue: "default"
    }
    Tweak {
        id: androidTabTweak
        owner: appTweaks.owner
        serviceName: appTweaks.serviceName
        key: "showAndroidTab"
        defaultValue: true
    }

}
