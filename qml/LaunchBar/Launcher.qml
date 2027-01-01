/*
 * Copyright (C) 2013 Christophe Chapuis <chris.chapuis@gmail.com>
 * Copyright (C) 2013 Simon Busch <morphis@gravedo.de>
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

import QtQuick 2.9
import LunaNext.Common 0.1
import LuneOS.Service 1.0
import LuneOS.System 1.0
import WebOSCompositorBase 1.0
import WebOSCoreCompositor 1.0

import "../LunaSysAPI" as LunaSysAPI
import "../Utils"

Item {
    id: launcherItem

    property Item gestureAreaInstance
    property Item windowManagerInstance
    property bool fullLauncherVisible: false

    //! The quick launch is up (QuickLaunchStache): the launch bar makes way
    //! for it, as 2.2.4's dock was what turned into it.
    property bool quickLaunchUp: false
    readonly property bool launchBarShown: launchBarInstance.state === "visible"
    function quickLaunchItems() { return launchBarInstance.quickLaunchItems(); }
    readonly property real launchBarHeight: launchBarInstance.height
    //! The launch bar's middle, down from item's top
    function launchBarCentreY(item) {
        return launchBarInstance.mapToItem(item, 0, launchBarInstance.height / 2).y;
    }

    // LunaSysMgr's SystemUiController::setLauncherShown() played these.
    FeedbackSound { id: launcherOpenSound; soundName: "LauncherOpenApp" }
    FeedbackSound { id: launcherCloseSound; soundName: "LauncherCloseApp" }
    onFullLauncherVisibleChanged: fullLauncherVisible ? launcherOpenSound.play() : launcherCloseSound.play()

    property bool launcherActive: state === "fullLauncher" || state === "justTypeLauncher"

    /*!
     * When a hardware key last toggled the launcher (CardsArea.toggleLauncher).
     *
     * On a phone with capacitive keys under the screen (BlackBerry KEY2), a
     * swipe up that starts low enough brushes the Home key on its way to the
     * gesture area: Home toggles the launcher as the finger lands, and the
     * gesture area toggles it again ~70-90 ms later when it recognises the
     * swipe - so the launcher flashed open and shut, or shut and open, on
     * roughly every other swipe. A swipe-up this soon after a key toggle is
     * the same intent and is not acted on twice. The window is a double
     * tap's 500 ms: several times the gap measured, and short enough not to
     * eat a deliberate swipe made just after pressing Home.
     */
    property real lastHardwareKeyToggleAt: 0
    readonly property int keyThenSwipeWindowMs: 500
    property bool justTypeLauncherActive: state === "justTypeLauncher"

    property ListModel appsModel: LunaSysAPI.ApplicationModel {}

    //! Emitted for every application the launcher, launch bar or Just Type
    //! starts, before the launch request goes out (CardLoading waits for it).
    signal launchingApplication(string appId)

    //! Opens the card an application already has and says whether it did:
    //! CardView.openCardForLaunch(), set by the shell. Unset, every launch
    //! goes through the card view as it always did.
    property var openExistingCard: null

    property QtObject appLauncher: AppLauncher {
        id: appLauncher
        clientName: "com.webos.surfacemanager.cardshell"
    }

    Keys.forwardTo: [ justTypeFieldInstance, fullLauncherInstance ]

    // JustType field
    JustTypeField {
        id: justTypeFieldInstance

        windowManagerInstance: launcherItem.windowManagerInstance

        anchors.top: parent.top
        // webOS 3's: 9 px under the status bar, 0.75 of the screen's short
        // side wide, as tall as its 50 px art; on a phone too (Lunacy's
        // JustType.kt)
        anchors.topMargin: Units.gu(0.9)
        width: Math.round(0.75 * Math.min(Settings.displayWidth, Settings.displayHeight))
        height: Units.gu(5);
        anchors.horizontalCenter: parent.horizontalCenter

        onShowJustType: (pressedKey, modifiers) => {
            if( !!__justTypeLauncherWindow ) {
                /*
                 * Focus first, then show.
                 *
                 * The state below takes the focus too, from its
                 * StateChangeScript, and that is too late: the launcher page
                 * reacts to being shown by focusing its search field, and the
                 * keyboard focus has to travel to the client before the client
                 * asks for an input panel. Lose that race and the web runtime
                 * creates the text model and sets its content type but never
                 * activates it - no activation request reaches the compositor,
                 * the input method is never told a field wants input, and no
                 * keyboard appears. Nothing retriggers it either, which is why
                 * leaving Just Type and coming back was the only way to get a
                 * keyboard: the second time, the window already had the focus.
                 *
                 * Measured on a sargo with the web runtime's own logging on:
                 * SetContentType at the tap and no panel, then a panel the
                 * moment the field was focused again with the window already
                 * focused.
                 */
                __justTypeLauncherWindow.takeFocus();

                launcherItem.state = "justTypeLauncher";
                launcherItem.__handOverJustTypeKey(pressedKey, modifiers);
            }
        }
    }

    // App launcher, which can slide up or down on demand
    FullLauncher {
        id: fullLauncherInstance

        iconSize: fullLauncherInstance.webOSTabletLayout ? WebOSPx.px(64) : WebOSPx.px(56);
        bottomMargin: launchBarInstance.height;

        anchors.left: parent.left
        anchors.right: parent.right
        // Its full height while hidden too, where only its top is anchored.
        // With none, the grids had no room until the launcher first opened, and
        // made most of their icons in the middle of that slide.
        height: launcherItem.height
        commonAppsModel: launcherItem.appsModel
        scrollingStopped: launcherItem.quickLaunchUp
    }

    // bottom area: launcher bar
    LaunchBar {
        id: launchBarInstance

        // webOS's 100 px on a tablet, Lunacy's 95 on a phone (TouchPad px)
        height: Settings.tabletUi ? Units.gu(10) : Units.gu(9.5);
        anchors.left: parent.left
        anchors.right: parent.right
        appsModel: launcherItem.appsModel

        onToggleLauncherDisplay: {
            if( launcherItem.state === "launchbar" ) {
                launcherItem.state = "fullLauncher";
            }
            else {
                launcherItem.state = "launchbar";
            }
        }
    }

    Binding {
        target: launchBarInstance
        property: "opacity"
        value: 0
        when: launcherItem.quickLaunchUp
        restoreMode: Binding.RestoreBindingOrValue
    }

    // Naming a tab: the shell's keyboard takes the bottom of the screen, so
    // the bar goes, and takes no touches meanwhile
    Binding {
        target: launchBarInstance
        property: "opacity"
        value: 0
        when: fullLauncherInstance.tabDialogShown
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: launchBarInstance
        property: "enabled"
        value: false
        when: fullLauncherInstance.tabDialogShown
        restoreMode: Binding.RestoreBindingOrValue
    }

    // An app dragged out of the full launcher, drawn again here above the
    // launch bar so it is not hidden behind the bar while it goes onto it.
    // The dragged item itself stays where it is - moving it to another parent
    // in mid-drag stops the bar's DropArea from following it - and is only
    // hidden from view while this copy shows it.
    ShaderEffectSource {
        id: draggedIconAboveBar

        readonly property Item icon: fullLauncherInstance.draggedIcon

        sourceItem: icon
        visible: icon.draggingActive
        hideSource: visible
        width: icon.width
        height: icon.height
        // The grid does not scroll during a drag, so following the item's own
        // x and y is enough to keep the copy over it.
        x: { icon.x; return icon.parent ? icon.parent.mapToItem(launcherItem, icon.x, icon.y).x : 0; }
        y: { icon.y; return icon.parent ? icon.parent.mapToItem(launcherItem, icon.x, icon.y).y : 0; }
    }

    // JustType launcher window container
    JustTypeLauncher {
        id: justTypeLauncherInstance

        anchors.left: parent.left
        anchors.right: parent.right
        height: launcherItem.height
    }

    state: "launchbar"

    states: [
        State {
            name: "hidden"
            PropertyChanges { target: launchBarInstance; state: "hidden" }
            PropertyChanges { target: fullLauncherInstance; state: "hidden" }
            PropertyChanges { target: justTypeFieldInstance; state: "hidden" }
            PropertyChanges { target: justTypeLauncherInstance; state: "hidden" }
            PropertyChanges { target: launcherItem; fullLauncherVisible: false }
        },
        State {
            name: "launchbar"
            PropertyChanges { target: launchBarInstance; state: "visible" }
            PropertyChanges { target: fullLauncherInstance; state: "hidden" }
            PropertyChanges { target: justTypeFieldInstance; state: "visible" }
            PropertyChanges { target: justTypeLauncherInstance; state: "hidden" }
            PropertyChanges { target: launcherItem; fullLauncherVisible: false }
            StateChangeScript { script: windowManagerInstance.switchToCardView() }
        },
        State {
            name: "fullLauncher"
            PropertyChanges { target: launchBarInstance; state: "visible" }
            PropertyChanges { target: fullLauncherInstance; state: "visible" }
            PropertyChanges { target: justTypeFieldInstance; state: "hidden" }
            PropertyChanges { target: justTypeLauncherInstance; state: "hidden" }
            PropertyChanges { target: launcherItem; fullLauncherVisible: true }
            StateChangeScript { script: windowManagerInstance.switchToLauncherView() }
        },
        State {
            name: "justTypeLauncher"
            PropertyChanges { target: launchBarInstance; state: "hidden" }
            PropertyChanges { target: fullLauncherInstance; state: "hidden" }
            PropertyChanges { target: justTypeFieldInstance; state: "hidden" }
            PropertyChanges { target: justTypeLauncherInstance; state: "visible" }
            PropertyChanges { target: launcherItem; fullLauncherVisible: true }
            StateChangeScript {
                script: {
                    if (__justTypeLauncherWindow) {
                        // take focus for receiving input events
                        __justTypeLauncherWindow.takeFocus();
                    }
                }
            }
            StateChangeScript { script: windowManagerInstance.switchToLauncherView() }
        }
    ]

    /*!
     * \brief Give the launcher application the key that opened Just Type.
     *
     * That first keystroke is what asked for Just Type in the first place, so it
     * arrives while the shell still has the keyboard focus and the launcher
     * window has none - JustTypeField consumes it to know it was typed at all.
     * Without handing it over the search field comes up empty and the letter is
     * simply gone, which is what "Just Type swallows the first letter" was.
     *
     * Replaying it on the seat is how the shell already talks to a focused
     * surface: CardView's back gesture sends Escape the same way. The state
     * change above has just taken the focus for this window, so the key goes
     * there and nowhere else.
     *
     * Shift is replayed around it, balanced, because the client works out its own
     * modifier state from the key events it was sent and it never saw the Shift
     * that is still being held - so a capital first letter would otherwise
     * arrive lowercase. Balanced rather than left down until the real release:
     * that release is swallowed by WebOSKeyFilter, which drops the first release
     * after a focus change, and a Shift left depressed would then capitalise the
     * rest of the word.
     */
    function __handOverJustTypeKey(pressedKey, modifiers) {
        if( pressedKey === 0 ) return; // the field was tapped, nothing was typed

        if( !compositor || !compositor.defaultSeat ) {
            console.warn("Launcher: no seat to hand the Just Type key to");
            return;
        }

        var seat = compositor.defaultSeat;
        var shifted = (modifiers & Qt.ShiftModifier) !== 0;

        if( shifted ) seat.sendKeyEvent(Qt.Key_Shift, true);
        seat.sendKeyEvent(pressedKey, true);
        seat.sendKeyEvent(pressedKey, false);
        if( shifted ) seat.sendKeyEvent(Qt.Key_Shift, false);
    }

    function launchApplication(id, params, successCB) {
        console.log("launching app " + id + " with params " + JSON.stringify(params));
        // An application with a card is opened there, by the shell, rather
        // than put in the card view to wait for it to raise itself (see
        // CardView.openCardForLaunch). The launch still goes out: it is what
        // hands the application its parameters - the chat a toast was for.
        if (!(openExistingCard && openExistingCard(id))) {
            state = "launchbar";
            launchingApplication(id);
        }
        appLauncher.launch(id, params, successCB, handleLaunchAppError)
    }

    Connections {
        target: launchBarInstance
        function onStartLaunchApplication(appId, appParams) {
            launchApplication(appId, appParams)
        }
    }

    Connections {
        target: fullLauncherInstance
        function onStartLaunchApplication(appId, appParams) {
            launchApplication(appId, appParams)
        }
    }

    function handleLaunchAppError(message) {
        console.log("Could not start application : " + message);
        state = "launchbar";
    }

    function expandLauncher() {
        state = "fullLauncher";
    }


    Connections {
        target: windowManagerInstance
        function onSwitchToLockscreen() {
            gestureAreaConnections.target = null;
            state = "hidden";
        }
        function onSwitchToDockMode() {
            gestureAreaConnections.target = null;
            state = "hidden";
        }
        function onSwitchToMaximize(window) {
            gestureAreaConnections.target = null;
            state = "hidden";
        }
        function onSwitchToFullscreen(window) {
            gestureAreaConnections.target = null;
            state = "hidden";
        }
        function onSwitchToCardView() {
            gestureAreaConnections.target = gestureAreaInstance;
            state = "launchbar";
        }
        function onSwitchToLauncherView() {
            gestureAreaConnections.target = gestureAreaInstance;
            if( !launcherActive ) {
                state = "fullLauncher";
            }
        }
    }

    ///////// gesture area management ///////////
    Connections {
        id: gestureAreaConnections
        target: gestureAreaInstance
        function onSwipeUpGesture(modifiers) {
            if( Date.now() - launcherItem.lastHardwareKeyToggleAt < launcherItem.keyThenSwipeWindowMs )
                return;
            if( state === "launchbar" ) {
                state = "fullLauncher";
            }
            else {
                state = "launchbar";
            }
        }
    }

    // Back, whenever the gestures are the launcher's
    Connections {
        target: gestureAreaConnections.target ? windowManagerInstance : null
        function onBackAction(modifiers) {
            state = "launchbar";
        }
    }

    Connections {
        enabled: !__justTypeLauncherWindow
        target: compositor
        function onSurfaceMapped(item) {
            if (item.type === "_WEBOS_WINDOW_TYPE_SYSTEM_UI" &&
                item.appId === "com.palm.launcher") 
            {
                initJustTypeLauncherApp(item);
            }
        }
    }

    function initJustTypeLauncherApp(window) {
        if( !__justTypeLauncherWindow )
        {
            __justTypeLauncherWindow = window;
            justTypeLauncherInstance.setLauncherWindow(window);
        }
    }

    property Item __justTypeLauncherWindow;
}
