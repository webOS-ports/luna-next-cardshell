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

import QtQuick 2.12
import LunaNext.Common 0.1
import LunaNext.Shell 0.1
import WebOSCompositorBase 1.0
import LuneOS.Components 1.0

import "CardView"
import "DockMode"
import "StatusBar"
import "LaunchBar"
import "WindowManager"
import "LunaSysAPI"
import "Utils"
import "Notifications"
import "Connectors"
import "LockScreen"
import "AppTweaks"
import "NFC"
import "CircleSearch"

// The window manager manages the switch between different window modes
//     (card, maximized, fullscreen, ...)
// All the card related management itself is done by the CardView component
WindowManager {
    id: windowManager

    property real screenwidth: windowManager.width
    property real screenheight: windowManager.height
    property real screenDPI: Settings.dpi

    signal showPowerMenu()

    /*
     * What the notification area lists, made once for whichever area is up -
     * at the bottom (notificationAreaInstance below) or in the status bar -
     * so that moving between them keeps it; see NotificationsMergedModel.
     * Held during First Use, as the areas are.
     */
    NotificationsMergedModel {
        id: notificationsModel
        objectName: "notificationMergedModel"
        compositorInstance: compositor
        held: windowManager.state === "firstuse"
        // the lock screen shows the list, with its dashboards, while it is up
        onLockScreen: lockScreen.dashboardsShown
    }
    // For the glance (CardShell's GlanceView), which shows an icon per application in it.
    readonly property var mergedNotificationsModel: notificationsModel

    // Where the notifications go may depend on how the screen is held. The
    // angle as well as the size: a square screen (the Titan Pocket's) is as
    // wide as it is high whichever way up it is.
    Binding {
        target: NotificationLayout
        property: "landscape"
        value: NotificationLayout.isLandscape(windowManager.width, windowManager.height,
                                              orientationHelper.orientationAngle)
    }

    states: [
        State {
            name: "firstuse"
            PropertyChanges { target: gestureAreaInstance; height: 0 }
            PropertyChanges { target: lockScreen; isFirstUse: true }
            PropertyChanges { target: cardViewInstance; keepCurrentCardMaximized: false }
        },
        State {
            name: "normal"
            // The gesture area's own height applies: 0 while Tweaks has it switched off.
            PropertyChanges { target: lockScreen; isFirstUse: false }
            PropertyChanges { target: cardViewInstance; keepCurrentCardMaximized: false }
        }
    ]

    gestureAreaInstance: gestureAreaInstance
    property bool gesturesEnabled: !lockScreen.locked && !dockMode.visible && state === "normal"

    //! True while an application's own window is what the screen is showing: a
    //! card of its own, with none of the shell's own UI in front of it. What the
    //! arrow keys mean depends on this - in the shell they move the launcher's
    //! selection, and in an application they are a finger on the glass.
    readonly property bool applicationForeground:
        gesturesEnabled && !launcherInstance.launcherActive &&
        (cardViewInstance.state === "maximizedCard" || cardViewInstance.state === "fullscreenCard")

    //! The window of the application in front, or null when the shell's own UI
    //! is. A function rather than a property because which card is in front
    //! changes without anything here to bind to, and whoever asks wants the
    //! answer now. Not compositor.activeSurface: that is empty for some
    //! applications - a browser_shell one, for instance - and the card view
    //! knows perfectly well what it is showing.
    function foregroundWindow() {
        return applicationForeground ? cardViewInstance.currentActiveWindow() : null;
    }

    //! The window whose application SAM is told is in front (LuneOSViewRoot
    //! hands it to surface-manager's getForegroundAppInfo): the card that holds
    //! the stage, unless the launcher covers it. Unlike applicationForeground it
    //! includes first use, whose card is just as much an application in front.
    readonly property Item appForegroundWindow:
        launcherInstance.launcherActive ? null : cardViewInstance.stageWindow
    //! The lockscreen's PIN, password or pattern entry is up.
    readonly property bool passcodeEntryShown: lockScreen.passcodeEntryShown
    function isScreenLocked() {
        return lockScreen.locked;
    }

    /*!
     * \brief Show or hide the full launcher.
     *
     * Exposed because the launcher is private to this component and a hardware
     * key arrives in a connector that cannot see it.
     *
     * Makes the same transition the launch bar's own button does rather than
     * setting launcherInstance.fullLauncherVisible: that property is driven by
     * the launcher's states, so writing it directly fights the state machine
     * instead of moving it.
     */
    function toggleLauncher() {
        if (lockScreen.locked)
            return;

        launcherInstance.lastHardwareKeyToggleAt = Date.now();
        launcherInstance.state =
            (launcherInstance.state === "fullLauncher") ? "launchbar" : "fullLauncher";
    }

    //! To the card view, for a hardware key: the launcher and the system menu
    //! close, and an open application goes back to its card. Only where the
    //! shell's gestures work (gesturesEnabled): the lock screen, dock mode
    //! and First Use are not left by a key either. In dock mode the status
    //! bar and the launch bar came back over the clock, and the next unlock
    //! went to the card view; First Use has no gesture area so that its
    //! application cannot be carded.
    function goHome() {
        if (!gesturesEnabled)
            return;

        statusBarInstance.hideSystemMenu();
        // As for toggleLauncher: the gesture area can see the same touch
        launcherInstance.lastHardwareKeyToggleAt = Date.now();
        cardViewInstance.leaveApplication();
        windowManager.switchToCardView();
    }

    //! Back, from a swipe left on the gesture area or the Escape key. With the
    //! system menu open it closes that and nothing else, as on LunaSysMgr
    //! (Key_CoreNavi_Back in SystemUiController::handleKeyEvent). With the
    //! on-screen keyboard up it closes that and nothing else; the next one is an
    //! ordinary back.
    function backHandler(modifiers) {
        if (circleSearchOverlay.phase !== "idle") {
            circleSearchOverlay.back();
            return;
        }
        if (statusBarInstance.systemMenuVisible) {
            statusBarInstance.hideSystemMenu();
            return;
        }
        if (overlaysManagerInstance.dismissKeyboard())
            return;
        windowManager.backAction(modifiers);
    }

    focus: true
    Keys.forwardTo: [ gestureAreaInstance, launcherInstance, cardViewInstance, volumeControl ]

    onSwitchToCardView: {
        // we're back to card view so no card should have the focus
        // for the keyboard anymore
    //    if( compositor )
    //        compositor.clearKeyboardFocus();
        takeKeyboardFocus();
    }

    //! Typing on a physical keyboard takes the edit pill away, as a press on the
    //! on-screen one does: it points at where the caret was.
    function closeEditPill() {
        editOverlay.hide();
    }

    // The full launcher takes the keyboard as well. The Home key opens it right
    // from Just Type, whose field kept its input otherwise, and the on-screen
    // keyboard or its suggestion bar stayed up over the launch bar.
    onSwitchToLauncherView: {
        if (!launcherInstance.justTypeLauncherActive)
            takeKeyboardFocus();
    }

    /*!
     * \brief Take the keyboard focus for the shell itself.
     *
     * Everything the shell does with a key - Just Type, the launcher's tabs,
     * cycling through cards - happens in a Keys handler somewhere under this
     * item, and a Keys handler only ever runs for the window's active focus item
     * or one of its parents. Several things here claim that focus while they are
     * up (the lock screen's pads, an application's own surface), and when they go
     * away Qt has nobody to hand it back to: the window is left with no active
     * focus item at all. Every key then reaches the compositor, is offered to the
     * key filters - which is why the volume keys still worked - and is dropped.
     * That is what "typing does nothing" was on a shell that had just started or
     * had just been unlocked, until something on screen was tapped.
     *
     * Deliberately not while the lock screen is up: the pads read the keyboard
     * themselves, which is how a PIN typed on a hardware keyboard gets in, and
     * they take the focus back as they fade in. Taking it here would only fight
     * them.
     */
    function takeKeyboardFocus() {
        if (lockScreen.locked)
            return;

        /*
         * An application in front keeps the keyboard; the shell only takes it
         * when its own UI is what is on screen.
         *
         * Taking it regardless is worse than it sounds. The compositor hands
         * keys to whichever surface holds the keyboard focus, and it also
         * refuses a text field: WaylandTextModel::textModelActivate declines an
         * activation whose surface is not the focused one ("activation declined
         * for non-focused surface"), so an application left without the keyboard
         * focus cannot be typed into and cannot raise a keyboard at all - the
         * input method is never even told a field was focused. Unlocking with an
         * application in front is how that happened: the lock screen's pads gave
         * the focus up, this took it, and nothing gave it back until the card
         * changed state.
         */
        var foreground = foregroundWindow();
        if (foreground && foreground.userData) {
            foreground.userData.takeFocus();
            return;
        }

        windowManager.forceActiveFocus();
    }

    //! The shell starts out with the focus its QML asks for, but only if nothing
    //! claimed it later during start-up - so ask for it once everything is up.
    Component.onCompleted: windowManager.takeKeyboardFocus()

    //! And again when the lock screen goes: it was holding the keyboard, and
    //! whichever pad had it is hidden now rather than passing it on.
    Connections {
        target: lockScreen
        function onLockedChanged() {
            if (!lockScreen.locked)
                windowManager.takeKeyboardFocus();
        }
    }

    Loader {
        anchors.top: parent.top
        anchors.left: parent.left

        width: 50
        height: 32

        // always on top of everything else!
        z: 1000

        Component {
            id: fpsTextComponent
            Text {
                color: "red"
                font.pixelSize: FontUtils.sizeToPixels("medium")
                text: fpsCounter.fps + " fps"

                FpsCounter {
                    id: fpsCounter
                }
            }
        }

        sourceComponent: systemService.fpsVisible ? fpsTextComponent : null;
    }
/*
    // Component already uses an Loader internally so need to do that again here 
    PerformanceOverlay {
        id: performanceOverlay
        z: 1000
        active: false
        onActiveChanged: {
            // User can disable performance UI by clicking on it 
            if (active !== systemService.performanceUIVisible)
                systemService.performanceUIVisible = active;
        }
    }
*/

    Item {
        id: background
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right

        z: -1; // the background item should always be behind other components

        Image {
            id: backgroundImage

            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            source: preferences.wallpaperFile
            asynchronous: true
            layer.mipmap: true
            // Decode once, for both orientations: a square of the panel's long
            // edge covers portrait and landscape alike. Following the screen
            // size changed the request on every turn, and the wallpaper was
            // decoded again from the JPEG each time - for the square wallpapers
            // that ship, to exactly the same image.
            sourceSize: Qt.size(longEdge, longEdge)
            readonly property int longEdge: Math.max(Settings.displayWidth, Settings.displayHeight)
        }
    }

    VolumeControl {
        id: volumeControl
        // An application in front, the screen unlocked, asks for the volume
        // keys with the window property "LuneOS_volumeKeys" set to "true": the
        // camera, to take a photo with them. Window properties arrive as
        // strings.
        passToWindow: {
            if (!windowManager.applicationForeground || !windowManager.appForegroundWindow)
                return false;
            var properties = windowManager.appForegroundWindow.windowProperties;
            return !!properties && String(properties["LuneOS_volumeKeys"]) === "true";
        }
    }

    ScreenShooter {
        id: screenShooter
    }

    // The camera shutter, as LunaSysMgr played it for every screen capture
    // (lunaSystemSoundScreenCapture).
    FeedbackSound {
        id: shutterSound
        soundName: "shutter"
    }

    ScreenShooterGradient {
        id: screenShooterGradient
        anchors.fill: parent
        z: 11
    }

    // Legacy webOS's Touch to Share ripple, ported to trigger on real NFC
    // tag presence instead
    NfcGlow {
        id: nfcGlowInstance
        anchors.fill: parent
        z: 11
    }

    // Acts on a scanned tag's content (open a link, call a number, ...)
    NfcAutoDispatch {
        id: nfcAutoDispatchInstance
    }

    // Volume down + power together take a screenshot. A right swipe on the
    // gesture area does, on a device without those two buttons.
    ScreenshotChord {
        id: screenshotChord
        volumeControl: volumeControl
        gestureArea: gestureAreaInstance

        onTriggered: {
            shutterSound.play();
            screenShooter.capture("");
            screenShooterGradient.startShootEffect();
        }
    }

    // Long press on the gesture area invokes Circle Search: freeze the screen,
    // circle a region, OCR it and act on the text.
    CircleSearchConnector {
        id: circleSearchConnector
        gestureArea: gestureAreaInstance
        // Opt-in: off until Tweaks > enableCircleSearch is turned on. `=== true`
        // (not `!== false`) so the long press stays a no-op until Tweaks answers.
        enabled: AppTweaks.circleSearchTweakValue === true
        onTriggered: circleSearchOverlay.open()
    }

    CircleSearchOverlay {
        id: circleSearchOverlay
        anchors.fill: parent
        screenShooter: screenShooter
        gestureArea: gestureAreaInstance
        screenLocked: lockScreen.locked
        compositorInstance: compositor
        frontWindow: windowManager.applicationForeground ? windowManager.appForegroundWindow : null
        keyboardTop: overlaysManagerInstance.keyboardRect.height > 0
                     ? overlaysManagerInstance.y + overlaysManagerInstance.keyboardRect.y : 0
        onFocusReleased: windowManager.takeKeyboardFocus()
    }

    Connections {
        target: gestureHandlerInstance
        function onScreenEdgeFlickEdgeBottom(timeout, pos) {
            if (!timeout && gestureAreaInstance.visible === false
                    && gesturesEnabled === true)
                gestureAreaInstance.swipeUpGesture(0);
        }
    }

    // luna-surfacemanager turns a client's wl_webos_shell_surface set_state into
    // fullscreenRequested() on the compositor (via WebOSSurfaceItem::
    // requestStateChange -> requestFullscreen). Nothing here was connected to
    // it, so "launch" of an app that is already running went as far as
    // WebAppWayland::Raise() in WAM, crossed Wayland, and then stopped - the
    // launch reported success and the card stayed where it was.
    //
    // focusApplication() is exactly the right response and already exists; it
    // was simply unreachable except over luna-service, which is why the
    // com.palm.systemmanager/focusApplication path worked while launch did not.
    //
    // minimizeRequested() is deliberately left alone: the card shell decides
    // for itself when a card goes back to the stack, and honouring a client's
    // minimize here would fight that.
    Connections {
        target: compositor

        function onFullscreenRequested(item) {
            if (item)
                cardViewInstance.focusApplication(item.appId);
        }
    }

    SystemService {
        id: systemService
        cardViewInstance: cardViewInstance
        compositorInstance: compositor
        screenShooter: screenShooter

        onPerformanceUIVisibleChanged: {
            performanceOverlay.active = performanceUIVisible;
        }
    }

    CardView {
        id: cardViewInstance

        compositorInstance: compositor
        gestureAreaInstance: gestureAreaInstance
        windowManagerInstance: windowManager
        appLifeEvents: LS.applicationManager
        launcherShown: launcherInstance.fullLauncherVisible
        quickLaunchUp: quickLaunchStache.up || quickLaunchWave.up

        maximizedCardTopMargin: cardViewInstance.state === "fullscreenCard" ? 0 : statusBarInstance.y + statusBarInstance.height

        anchors.top: parent.top
        // Fullscreen covers the gesture area too, which is hidden then; the
        // bottom margin under it (a notch turned to the bottom) stays clear.
        anchors.bottom: cardViewInstance.state === "fullscreenCard" ? gestureAreaInstance.bottom : notificationAreaInstance.top
        anchors.left: parent.left
        anchors.right: parent.right

        // The card list under all the rest; an open card over Just Type and
        // the launcher, under the dashboard and the status bar, or over
        // everything when fullscreen - but under the launcher while that is
        // open over it (CardView.behindLauncher).
        z: cardViewInstance.state === "cardList" || launcherInstance.launcherActive ? 0
         : cardViewInstance.state === "maximizedCard" ? 2 : 3
    }

    //! A hardware key launched appId; the launcher reports its own launches.
    //! The card view puts a card in the stack for it while it starts.
    function expectLaunch(appId) {
        cardViewInstance.expectLaunch(appId);
    }

    Launcher {
        id: launcherInstance

        gestureAreaInstance: gestureAreaInstance
        windowManagerInstance: parent
        quickLaunchUp: quickLaunchStache.up || quickLaunchWave.up

        anchors.top: statusBarInstance.bottom
        anchors.bottom: notificationAreaInstance.top
        anchors.left: parent.left
        anchors.right: parent.right

        // Sat behind the lock screen purely on z-order (1 vs LockScreen's
        // 700) before this - fine as long as the lock screen's own visuals
        // are fully opaque everywhere, which is apparently not always true
        // (intermittently visible behind the padlock screen). Hidden
        // outright instead, the same defensive way notificationAreaInstance
        // right below already is.
        visible: !lockScreen.visible

        z: 1 // on top of cardview when no card is active

        onLaunchingApplication: (appId) => cardViewInstance.expectLaunch(appId)
        openExistingCard: (appId) => cardViewInstance.openCardForLaunch(appId)
    }

    Loader {
        id: notificationAreaInstance

        /*
         * Always above the gesture area, also while the lock screen hides it. The cards hang from
         * this area, and following the gesture area's visibility made every open application's
         * window 40 pixels taller when the screen locked and shorter again on unlocking: each
         * display off and on resized and reallocated their buffers, for nothing, as the lock
         * screen covers them. With the gesture area switched off its height is 0, so top is bottom.
         */
        anchors.bottom: gestureAreaInstance.top
        anchors.left: parent.left
        anchors.right: parent.right

        visible: !lockScreen.visible

        z: 2 // on top of cardview when no card is active

        /*
         * At the bottom, as on a phone, unless Settings' Notifications page put
         * them in the status bar (StatusBar's notificationAreaInstance) for the
         * way the screen is held; one or the other is there, both showing
         * notificationsModel, and the one that comes up is made afresh.
         *
         * Not there is an empty item, not an inactive Loader: a Loader keeps
         * the size of the item it unloads, and the cards, the launcher and the
         * dismiss area hang from its top - they stayed short of the bottom by
         * the list that had gone.
         */
        Component {
            id: noNotificationArea
            Item {}
        }

        Connections {
            target: NotificationLayout
            function onAtTopChanged() { notificationAreaInstance.placeArea(); }
        }

        Component.onCompleted: placeArea()

        function placeArea() {
            if (NotificationLayout.atTop) {
                notificationAreaInstance.sourceComponent = noNotificationArea;
                return;
            }
            notificationAreaInstance.setSource("Notifications/NotificationArea.qml",
                      {"compositorInstance": compositor,
                       "mergedModel": notificationsModel,
                       "windowManagerInstance": windowManager,
                       /*
                        * As tall as LunaSysMgr let the phone's dashboards grow
                        * (DashboardWindowContainer::calculateScrollProperties):
                        * up to where the cards keep their minimum, 0.26 / 2 / 0.40
                        * = 32.5% of the screen's height below the status bar
                        * (CardWindowManager's kMinimumWindowScale and
                        * kWindowOriginRatio). More entries scroll.
                        */
                       "maxDashboardWindowHeight": Qt.binding(() => {
                           return Math.max(0, gestureAreaInstance.y - statusBarInstance.height
                                              - 0.325 * windowManager.height - Units.gu(1));
                       })});
        }
    }

    // Collapses the expanded notification area on a tap anywhere outside it; see
    // NotificationDismissArea. Declared after the cards, launcher and
    // notification area and before the status bar, so it sits over the first
    // two and under the bar - and under the tablet's list, which hangs from it.
    NotificationDismissArea {
        id: notificationDismissArea
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: notificationAreaInstance.top
        z: 2

        // the bottom area sits above the gesture area, the top one in the bar
        notificationArea: NotificationLayout.atTop ? statusBarInstance.notificationArea
                                                   : notificationAreaInstance.item
        launcher: launcherInstance
        windowManagerInstance: windowManager
    }

    // While an alert is up, a press anywhere outside it closes it, as a tap
    // on the gesture area already did; until now tapping elsewhere left it
    // sitting there. The press is taken, so what is underneath does not also
    // react to a tap that only meant "go away". It sits just under the alert
    // area and exists only while there is an alert.
    MouseArea {
        id: alertDismissArea

        anchors.fill: parent
        z: 3

        enabled: alertWindowsAreaInstance.visible && alertWindowsAreaInstance.maxHeight > 0
        visible: enabled

        onPressed: alertWindowsAreaInstance.closeAll()
    }

    AlertWindowsArea {
        id: alertWindowsAreaInstance

        /* Phone ui gives alerts a full width bar resting on the notification
         * area. Tablet ui floats them instead, in a panel hanging from the top
         * right corner under the status bar - that is where LunaSysMgr put them
         * too: positionAlertWindowContainer() placed a container
         * kTabletNotificationContentWidth (320) wide against the top right of
         * the positive space. The inset is measured off webOS 3.0.5 on a
         * touchpad rather than taken from kTabletAlertWindowPadding (5), since
         * that 5 was on top of the transparent border baked into the popup
         * background image, which the panel drawn here does not have.
         */
        readonly property real tabletInset: Units.length(14)

        anchors.top: Settings.tabletUi ? statusBarInstance.bottom : undefined
        anchors.topMargin: Settings.tabletUi ? tabletInset : 0
        anchors.bottom: Settings.tabletUi ? undefined
                                          : (gestureAreaInstance.visible ? gestureAreaInstance.top : gestureAreaInstance.bottom)

        // Placed outright rather than anchored horizontally, so the two layouts
        // do not have to hand a left anchor back and forth. The width is the
        // alert itself plus the panel margin it sits in.
        width: Settings.tabletUi ? Units.length(320) + 2 * contentMargin : parent.width
        x: Settings.tabletUi ? parent.width - width - tabletInset : 0

        // The tablet panel is a rounded black rectangle even when empty, so it must only exist
        // while an alert does (maxHeight is 0 otherwise); the phone bar is a plain strip.
        // Over the lock screen only for an incoming call or an alert that asked
        // to be usable while locked, the alarm.
        visible: (!lockScreen.visible || lockScreenAlertShowing) && (!Settings.tabletUi || maxHeight > 0)
        windowManagerItem: windowManager
        compositorInstance: compositor
        screenLocked: lockScreen.visible
        // An application's alerts wait for the end of First Use, as its
        // notifications do; a call and the alarm still come up.
        appAlertsHeld: windowManager.state === "firstuse"
        modalSpaceBottom: gestureAreaInstance.visible ? gestureAreaInstance.y : gestureAreaInstance.y + gestureAreaInstance.height
        maxAlertHeight: modalSpaceBottom - (statusBarInstance.y + statusBarInstance.height)
                        - (Settings.tabletUi ? 2 * tabletInset : 0)

        z: lockScreen.visible && lockScreenAlertShowing ? lockScreen.z + 1 : 4 // just under the keyboard
    }

    KeyboardOverlay {
        id: overlaysManagerInstance
        keyboardStatus: hardwareKeyboardStatus

        anchors.top: statusBarInstance.bottom
        /*
         * Above the notifications at the bottom, as the application is: a
         * keyboard - or only its suggestion bar, under a physical keyboard - was
         * drawn over them, and a notification that came in while a field had
         * the focus shrank the application for a bar that could not be seen.
         * Legacy kept that bar showing under a maximised card. Down to the
         * gesture area still over a fullscreen card, which covers the
         * notifications, and over the lock screen, which hides them.
         */
        anchors.bottom: lockScreen.visible || cardViewInstance.state === "fullscreenCard"
                        ? (gestureAreaInstance.visible ? gestureAreaInstance.top : gestureAreaInstance.bottom)
                        : notificationAreaInstance.top
        anchors.left: parent.left
        anchors.right: parent.right

        visible: !lockScreen.visible || lockScreen.needKeyboard
        compositorInstance: compositor

        // On top of everything (including fullscreen), and of Circle Search
        // while its field is typed in, and of the lock screen for its password
        z: circleSearchOverlay.editing ? circleSearchOverlay.z + 1
           : lockScreen.needKeyboard ? lockScreen.z + 1 : 4
    }

    DockMode {
        id: dockMode

        anchors.top: statusBarInstance.bottom
        anchors.bottom: gestureAreaInstance.visible ? gestureAreaInstance.top : gestureAreaInstance.bottom
        anchors.left: parent.left
        anchors.right: parent.right

        windowManagerInstance: windowManager
        compositorInstance: compositor

        z: 5 // fullscreen window, above keyboard
    }

    SIMPinWindowArea {
        id: simPinWindowArea

        anchors.top: statusBarInstance.bottom
        anchors.bottom: gestureAreaInstance.visible ? gestureAreaInstance.top : gestureAreaInstance.bottom
        anchors.left: parent.left
        anchors.right: parent.right

        windowManagerInstance: windowManager
        compositorInstance: compositor

        visible: !lockScreen.visible && simPinWindowArea.simPinWindowPresent

        z: 5 // fullscreen window, above keyboard
    }

    LockScreen {
        id: lockScreen

        z: 700

        windowManagerInstance: windowManager
        notificationsModel: notificationsModel
        compositorInstance: compositor
        alertShowing: alertWindowsAreaInstance.lockScreenAlertShowing
        // Both start below the status bar
        keyboardTop: overlaysManagerInstance.keyboardRect.height > 0 ? overlaysManagerInstance.keyboardRect.y : 0

        isFirstUse: false

        anchors.top: statusBarInstance.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
    }

    /*! The shell's own Select All/Cut/Copy/Paste overlay.
     *
     * Fills the card area rather than sitting inside the status bar, because
     * the pill has to be able to appear over the application and a press
     * anywhere outside it has to dismiss it.
     */
    EditOverlay {
        id: editOverlay

        anchors.fill: parent
        compositorInstance: compositor
        foregroundWindow: windowManager.foregroundWindow
        // Just Type is an application too, shown by the launcher rather than
        // the card view, so it is not covered by applicationForeground.
        applicationForeground: windowManager.applicationForeground ||
                               (!lockScreen.locked && launcherInstance.justTypeLauncherActive)

        keyboardService: KeyboardService {}
        onKeysUnwanted: overlaysManagerInstance.keepKeysDown()

        // The keyboard is a sibling here, inset by the status bar above it.
        keyboardRect: Qt.rect(overlaysManagerInstance.x + overlaysManagerInstance.keyboardRect.x,
                              overlaysManagerInstance.y + overlaysManagerInstance.keyboardRect.y,
                              overlaysManagerInstance.keyboardRect.width,
                              overlaysManagerInstance.keyboardRect.height)
    }

    //! The loupe over a selection's end while a finger drags it.
    CaretMagnifier {
        id: caretMagnifier

        anchors.fill: parent
        compositorInstance: compositor
        foregroundWindow: windowManager.foregroundWindow
        editable: editOverlay.editable
        keyboardRect: editOverlay.keyboardRect
    }

    /*
     * The finger, for the loupe: watched, never taken, as for the pill. Not
     * the pill's own watcher, which is off while the pill is up - and a
     * selection handle is dragged right after the long press that put the
     * pill up, so that press would never have been seen.
     */
    Item {
        anchors.fill: parent
        z: 1000

        enabled: editOverlay.editable

        PointHandler {
            id: caretMagnifierMonitor

            /*
             * A hold that turned into a drag: the finger is carrying the caret,
             * so the pill the hold raised (or is waiting to raise) is out of
             * the way until the finger lifts, and then comes up at the caret,
             * as legacy's did after its tap-and-hold.
             */
            property bool pillAfterDrag: false

            onActiveChanged: {
                if (caretMagnifierMonitor.active) {
                    caretMagnifierMonitor.pillAfterDrag = false;
                    caretMagnifier.press(caretMagnifierMonitor.point.position.x,
                                         caretMagnifierMonitor.point.position.y);
                } else {
                    var x = caretMagnifierMonitor.point.position.x;
                    var y = caretMagnifierMonitor.point.position.y;
                    caretMagnifier.release();
                    if (caretMagnifierMonitor.pillAfterDrag) {
                        caretMagnifierMonitor.pillAfterDrag = false;
                        var caret = editOverlay.caretRectangle();
                        if (caret !== undefined && caret !== null)
                            editOverlay.showForHold(caret.x + caret.width / 2,
                                                    caret.y + caret.height / 2);
                        else
                            editOverlay.showForHold(x, y);
                    }
                }
            }

            onPointChanged: {
                if (!caretMagnifierMonitor.active)
                    return;

                caretMagnifier.move(caretMagnifierMonitor.point.position.x,
                                    caretMagnifierMonitor.point.position.y);

                if (caretMagnifier.held && caretMagnifier.dragging
                        && !caretMagnifierMonitor.pillAfterDrag) {
                    caretMagnifierMonitor.pillAfterDrag = true;
                    editPressTimer.stop();
                    if (!editOverlay.spellingMode)
                        editOverlay.hide();
                }
            }
        }
    }

    /*
     * The finger, for the keyboard a hold keeps down: until it lifts, and not
     * through the next press. Watched whenever an application is in front: the
     * loupe's watcher is off until a field is typed in, and the pill's while
     * the pill is up, which it is before the finger that raised it lifts.
     */
    Item {
        anchors.fill: parent
        z: 1000

        enabled: editOverlay.applicationForeground

        PointHandler {
            id: keysFingerMonitor
        }
    }
    Binding {
        target: overlaysManagerInstance
        property: "fingerDown"
        value: keysFingerMonitor.active && editOverlay.applicationForeground
    }

    /*!
     * \brief A long press on the text is what asks for that pill.
     *
     * Where the hand expects it, and where legacy's selection pill came from -
     * not a long press on the application's title in the status bar, which
     * nobody would think to try.
     *
     * The press is only watched, never taken: a PointHandler holds a passive
     * grab, so the touch still reaches the application underneath and whatever
     * it does with a long press of its own is unchanged. A field that is not
     * typed in yet takes the focus from the hold itself, so the press is watched
     * then too: EditOverlay.showForHold() tells such a hold from the others.
     *
     * Nor is any press that starts on the on-screen keyboard: it lies under
     * this, and a held key or a key tapped with the caret in a misspelled word
     * is typing, not a request for a pill on top of the keys.
     */
    Item {
        anchors.fill: parent
        z: 1000 // under the pill itself, over the cards

        // Nor while a hold-and-drag is carrying the caret: the pill comes up
        // when that finger lifts, not under it when it pauses.
        enabled: editOverlay.applicationForeground && !editOverlay.visible
                 && !caretMagnifierMonitor.pillAfterDrag

        PointHandler {
            id: editPressMonitor

            //! Where the finger went down, to tell a hold from a drag.
            property point pressedAt

            //! Whether there was a selection under the finger as it went down.
            property bool selectedAtPress: false

            //! Whether the finger went down on the keyboard, which makes this
            //! press none of the pill's business from start to finish.
            property bool pressedOnKeyboard: false

            //! Whether a field was being typed in as it went down.
            property bool editableAtPress: false

            //! Whether the keyboard was down then: a hold leaves it there.
            property bool keysDownAtPress: false

            onActiveChanged: {
                if (editPressMonitor.active) {
                    editPressMonitor.pressedOnKeyboard =
                        editOverlay.onKeyboard(editPressMonitor.point.position.x,
                                               editPressMonitor.point.position.y);
                    if (editPressMonitor.pressedOnKeyboard) {
                        editTapTimer.stop();
                        spellingTapTimer.stop();
                        editPressTimer.stop();
                        editOverlay.stopWaitingForCaret();
                        return;
                    }

                    editPressMonitor.pressedAt = editPressMonitor.point.position;
                    editPressMonitor.editableAtPress = editOverlay.editable;
                    editPressMonitor.keysDownAtPress = overlaysManagerInstance.keyboardRect.height <= 0;
                    editPressMonitor.selectedAtPress = editOverlay.hasSelection;
                    editTapTimer.stop();
                    spellingTapTimer.stop();
                    editOverlay.stopWaitingForCaret();
                    editPressTimer.restart();
                } else {
                    if (editPressMonitor.pressedOnKeyboard) {
                        editPressMonitor.pressedOnKeyboard = false;
                        return;
                    }

                    // The hold timer still running means the finger neither
                    // moved off nor stayed down long enough: that was a tap.
                    // One that brought up a field is a tap to type in it.
                    var wasTap = editPressTimer.running && editPressMonitor.editableAtPress;
                    editPressTimer.stop();

                    if (wasTap && editPressMonitor.selectedAtPress)
                        editTapTimer.restart();
                    else if (wasTap)
                        spellingTapTimer.restart();
                }
            }

            onPointChanged: {
                if (!editPressMonitor.active || editPressMonitor.pressedOnKeyboard)
                    return;

                var dx = editPressMonitor.point.position.x - editPressMonitor.pressedAt.x;
                var dy = editPressMonitor.point.position.y - editPressMonitor.pressedAt.y;

                // Moved: that is a drag, a flick or a selection, none of which
                // is a request for the pill.
                if (dx * dx + dy * dy > Units.gu(1.5) * Units.gu(1.5))
                    editPressTimer.stop();
            }
        }

        /*
         * A tap on a selection raises the pill at once, as legacy's did: its
         * mouse-down remembered a press on the selected text and the mouse-up
         * showed the widget with no hold in between.
         *
         * The shell does not know where the selection is, so it asks the other
         * way round: the press found a selection, and a moment after the lift
         * it is still there. A tap anywhere else collapses the selection, so
         * that one does not come back as a selection and gets no pill. The
         * moment is for the input method's report to arrive.
         */
        Timer {
            id: editTapTimer

            interval: 150
            repeat: false

            onTriggered: if (editOverlay.editable && editOverlay.hasSelection && !editOverlay.visible)
                             editOverlay.showAt(editPressMonitor.pressedAt.x,
                                                editPressMonitor.pressedAt.y)
        }

        /*
         * A tap on a misspelled word raises its suggestions, as legacy's
         * spelling widget did on a tap.
         *
         * The shell does not know where the words are, and the keyboard is what
         * says which one is wrong: it reports the misspelled word the caret is in
         * after the tap has put the caret there, so there is a moment to wait for
         * that report, a little longer than the selection tap's. A tap on a word
         * that is fine, or anywhere else, leaves nothing reported and no pill.
         */
        Timer {
            id: spellingTapTimer

            interval: 250
            repeat: false

            onTriggered: {
                var suggestions = editOverlay.keyboardService
                                  ? editOverlay.keyboardService.spellingSuggestions : [];

                if (editOverlay.editable && !editOverlay.visible
                        && !editOverlay.hasSelection && suggestions.length > 0)
                    editOverlay.showSuggestionsAtWord(editPressMonitor.pressedAt.x,
                                                      editPressMonitor.pressedAt.y)
            }
        }

        Timer {
            id: editPressTimer

            //! Legacy's tap-and-hold time, from startTapAndHoldTimer: 700 ms.
            interval: 700
            repeat: false

            onTriggered: {
                // The caret may come to the hold only later: the overlay says
                // keysUnwanted() when it has, and there is a pill for it.
                editOverlay.showForHold(editPressMonitor.point.position.x,
                                        editPressMonitor.point.position.y,
                                        !editPressMonitor.editableAtPress,
                                        editPressMonitor.keysDownAtPress);
            }
        }
    }

    StatusBar {
        id: statusBarInstance

        notificationsModel: notificationsModel

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        /*
         * Tall enough for the panel's own hardware to fall inside the bar.
         *
         * Units.gu(3) was the whole story while every panel was a rectangle. On
         * one with a notch it is not: the cutout on radon is 102px deep against a
         * 54px bar, so an app maximized directly below the bar had its top corner
         * cut away by the camera. StatusBar works out how tall it has to be and
         * keeps its contents at gu(3) inside that, so this is the only place the
         * extra height has to be honoured - every other surface here already
         * anchors to statusBarInstance.bottom, and maximizedCardTopMargin above is
         * derived from it, so all of them inset together.
         *
         * Unchanged on every device that declares no cutout: barHeight is then
         * exactly contentHeight: Units.gu(3), or 2.8 on a tablet.
         */
        height: statusBarInstance.barHeight

        z: 2 // can only be hidden by a fullscreen window

        windowManagerInstance: windowManager
        gestureHandlerInstance: windowManager.gestureHandlerInstance
        fullLauncherVisible: launcherInstance.fullLauncherVisible
        justTypeLauncherActive: launcherInstance.justTypeLauncherActive
        compositorInstance: compositor

        // Exhibition mode drives the app menu in the status bar: it shows the
        // page on show, and tapping it opens the exhibition page list.
        dockModeAppMenuTitle: dockMode.currentPageTitle
        onDockModeMenuToggled: dockMode.toggleAppMenu();

        onShowPowerMenu: windowManager.showPowerMenu();
    }

    /*
     * webOS 2.2.4's quick launch: a swipe up from the gesture area, held still
     * above it, brings the launch bar's apps up along a band that follows the
     * finger; lifting over one launches it. Phones only: LunaCE, which the
     * tablets follow, had no such gesture by default.
     *
     * As 2.2.4 had it, a dashboard or the system menu that is open closes
     * first, and it is not there while locked or in dock mode (gesturesEnabled)
     * or over a fullscreen card (the gesture area is hidden then). Tweaks'
     * "Wave Launcher" (on by default) turns it off, as the tablets' wave.
     */
    QuickLaunchStache {
        id: quickLaunchStache

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: gestureAreaInstance.top
        topLimit: statusBarInstance.barHeight

        z: 4.5 // over the keyboard, under dock mode and a fullscreen card

        onLaunchApp: (appId) => launcherInstance.launchApplication(appId, {})
        onToggleLauncher: launcherInstance.state = launcherInstance.launcherActive ? "launchbar" : "fullLauncher"
    }

    Connections {
        target: gestureAreaInstance
        function onQuickLaunchStarted(sceneX, sceneY) {
            notificationDismissArea.collapse();
            statusBarInstance.hideSystemMenu();
            quickLaunchStache.apps = launcherInstance.quickLaunchItems();
            quickLaunchStache.dockWasShown = launcherInstance.launchBarShown;
            var p = quickLaunchStache.mapFromItem(null, sceneX, sceneY);
            quickLaunchStache.start(p.x, p.y);
        }
        function onQuickLaunchMoved(sceneX, sceneY) {
            var p = quickLaunchStache.mapFromItem(null, sceneX, sceneY);
            quickLaunchStache.move(p.x, p.y);
        }
        function onQuickLaunchEnded(sceneX, sceneY) {
            var p = quickLaunchStache.mapFromItem(null, sceneX, sceneY);
            quickLaunchStache.end(p.x, p.y);
        }
        function onQuickLaunchCanceled() {
            quickLaunchStache.cancel();
        }
    }

    /*
     * LunaCE's wave launcher, on a tablet with Tweaks' "Wave Launcher" on (the
     * default; LunaCE had it opt-in): a finger drawn up along the left or
     * right edge of the screen brings the launch bar up as a wave. Not over a
     * fullscreen card, as the phones' quick launch.
     */
    QuickLaunchWave {
        id: quickLaunchWave

        anchors.fill: parent
        barHeight: launcherInstance.launchBarHeight

        z: 4.5 // over the keyboard, under dock mode and a fullscreen card

        onLaunchApp: (appId) => launcherInstance.launchApplication(appId, {})
        onToggleLauncher: launcherInstance.state = launcherInstance.launcherActive ? "launchbar" : "fullLauncher"
    }

    EdgeSwipeUp {
        id: waveEdges

        anchors.top: statusBarInstance.bottom
        anchors.bottom: gestureAreaInstance.top
        anchors.left: parent.left
        anchors.right: parent.right
        // LunaCE's 30 px, in TouchPad pixels (its grid unit is 10): a finger's
        // width at the edge, as on the TouchPad, not a share of the launch bar
        border: 30 * Units.gu(1) / 10
        distance: 30 * Units.gu(1) / 10

        enabled: Settings.tabletUi && AppTweaks.waveLauncherTweakValue !== false
                 && windowManager.gesturesEnabled && cardViewInstance.state !== "fullscreenCard"
        z: 4.6 // watching over the cards and the keyboard

        onStarted: (sceneX, sceneY) => {
            notificationDismissArea.collapse();
            statusBarInstance.hideSystemMenu();
            quickLaunchWave.apps = launcherInstance.quickLaunchItems();
            quickLaunchWave.dockWasShown = launcherInstance.launchBarShown;
            quickLaunchWave.barCentreY = launcherInstance.launchBarCentreY(quickLaunchWave);
            var p = quickLaunchWave.mapFromItem(null, sceneX, sceneY);
            quickLaunchWave.start(p.x, p.y);
        }
        onMoved: (sceneX, sceneY) => {
            var p = quickLaunchWave.mapFromItem(null, sceneX, sceneY);
            quickLaunchWave.move(p.x, p.y);
        }
        onEnded: (sceneX, sceneY) => {
            var p = quickLaunchWave.mapFromItem(null, sceneX, sceneY);
            quickLaunchWave.end(p.x, p.y);
        }
        onCanceled: quickLaunchWave.cancel()
    }

    // Locked or into dock mode with a finger still up: it goes away unused
    onGesturesEnabledChanged: if (!gesturesEnabled) { quickLaunchStache.cancel(); quickLaunchWave.cancel(); }

    LunaGestureArea {
        id: gestureAreaInstance

        onSwipeLeftGesture: (modifiers) => windowManager.backHandler(modifiers)

        // A long press opens Circle Search: letting go is no tap then
        holdTaken: circleSearchConnector.enabled

        // Tweaks > Wave Launcher, as the tablets' edge wave; on until Tweaks answers
        quickLaunchEnabled: !Settings.tabletUi && windowManager.gesturesEnabled
                            && AppTweaks.waveLauncherTweakValue !== false

        // Tweaks > Show gesture area; shown until Tweaks answers.
        enableGestureArea: AppTweaks.gestureAreaTweakValue !== false
        onEnableGestureAreaChanged: console.log("INFO: Gesture area " + (enableGestureArea ? "enabled" : "disabled"));

        anchors.bottom: parent.bottom
        /*
         * Lifted clear of anything against the bottom edge of the panel.
         *
         * Zero on radon held the normal way up - its notch is at the top - and
         * 102px when it is turned over, which is exactly the depth of the notch
         * that is then underneath this strip. Without it the gesture handle and
         * its touch area sit inside the camera hole: the handle is invisible and
         * a swipe from the very bottom lands on glass with no pixels behind it.
         *
         * Everything above anchors to gestureAreaInstance.top (or .bottom when
         * the area is switched off, which is still above the hole), so lifting
         * this lifts the rest with it.
         */
        anchors.bottomMargin: ScreenShape.bottomInset(orientationHelper.orientationAngle)
        anchors.left: parent.left
        anchors.right: parent.right
        height: gestureAreaInstance.enableGestureArea ? Units.gu(4) : Units.gu(0);

        // Hidden under a fullscreen card. A flick up from the bottom edge of
        // the screen still takes it back to the cards: see
        // onScreenEdgeFlickEdgeBottom, which stands in for a hidden area.
        // Not while the launcher is open over that card: nothing of the
        // launcher is down here, and the card showed through.
        visible: !lockScreen.visible && gestureAreaInstance.enableGestureArea
                 && (cardViewInstance.state !== "fullscreenCard"
                     || launcherInstance.launcherActive || shownOverFullscreen)

        // A fullscreen card asks for the area over its bottom edge, without a
        // change of its size, with the window property "LuneOS_gestureArea" set
        // to "true": for as long as it shows its own bars. It does not go away
        // under a finger, nor while Circle Search has the screen frozen.
        readonly property bool shownOverFullscreen: {
            var window = windowManager.appForegroundWindow;
            var properties = window ? window.windowProperties : null;
            return (!!properties && String(properties["LuneOS_gestureArea"]) === "true")
                   || gestureAreaInstance.pressed || circleSearchOverlay.phase !== "idle";
        }

        z: 3 // the gesture area is in front of everything, like the fullscreen window
    }
}
