import QtQuick 2.0
import LunaNext.Common 0.1
import WebOSCompositorBase 1.0
import WebOSCoreCompositor 1.0
import LuneOS.Service 1.0

import "../Utils"
import "../DockMode"
import "../WindowStateStub.js" as WindowState

Item {
    id: cardViewItem

    property QtObject compositorInstance
    property Item gestureAreaInstance
    property Item windowManagerInstance
    // SAM's application life events (LS.applicationManager); see below.
    property QtObject appLifeEvents

    property real maximizedCardTopMargin;
    property real defaultWindowWidth: cardViewItem.width
    property real defaultWindowHeight: cardViewItem.height - maximizedCardTopMargin

    // A new xdg_shell window starts at the size its card is about to give it,
    // not at the output size: for Waydroid each size change is a display
    // hotplug in Android, and two in a row can crash it.
    Binding {
        target: cardViewItem.compositorInstance
        property: "defaultWindowSize"
        value: Qt.size(cardViewItem.defaultWindowWidth, cardViewItem.defaultWindowHeight)
    }

    //! Asks for an application's appinfo.json (getAppInfo): calls done(info),
    //! or done(null) when it could not be had. Each card asks once, through
    //! its wrapper (CardWindowWrapper.appInfo); the tests replace it.
    property var lookUpAppInfo: function (appId, done) {
        appInfoService.call("luna://com.webos.service.applicationManager/getAppInfo",
            JSON.stringify({ "id": appId }),
            function (message) {
                var response = JSON.parse(message.payload);
                done(response.returnValue && response.appInfo ? response.appInfo : null);
            },
            function (message) {
                console.warn("CardView: no app info for " + appId + ": " + message);
                done(null);
            });
    }

    LunaService {
        id: appInfoService
        name: "com.webos.surfacemanager.cardshell"
    }

    // The app info a loading card asked for, for the window that took its
    // place: the card model lists a window before surfaceMapped wraps it
    // (CardGroupModel.addWindow), so the window often has no wrapper yet.
    property var __handedAppInfo: null

    function __handOverAppInfo(loadingCard, window) {
        var from = loadingCard ? loadingCard.userData : null;
        if( !from || from.appInfoFor === "" || !window )
            return;
        if( window.appId && String(window.appId) !== from.appInfoFor )
            return;
        if( window.userData )
            window.userData.takeAppInfo(from.appInfoFor, from.appInfo);
        else
            __handedAppInfo = { "window": window, "appId": from.appInfoFor, "info": from.appInfo };
    }

    property bool keepCurrentCardMaximized: false
    //! The launcher is up over the card view
    property bool launcherShown: false
    //! A quick launch is up: the cards stay where they are
    property bool quickLaunchUp: false

    //! The card that holds the stage - maximized or fullscreen - or null while
    //! every card is carded. Unlike currentActiveWindow(), this can be bound
    //! to. It goes back to null by itself when the window is destroyed.
    property Item stageWindow: null

    //! The card left open under the launcher, or null. The launcher opened
    //! over an open card (its key, Just Type) and the card stayed maximized
    //! behind it, without the keyboard; closing the launcher opens it again,
    //! as LunaSysMgr did (OverlayWindowManager::slotLauncherOpened and
    //! slotLauncherClosed, focusMaximizedCardWindow), in webOS 2.2.4 and
    //! LunaCE. It went back to the card view.
    property Item behindLauncher: null

    // The corner radius of a window at full size. LunaSysMgr clipped a card to
    // a rounded rect of 25 px in window pixels (CardWindow.cpp, on devices with
    // a grid unit of 10) and its screen corners were 24 px, so 2.5 grid units;
    // each card scales it down with itself (CardWindowWrapper).
    //
    // That 25 px rounded rect is LunaSysMgr's software path, though. On the
    // TouchPad the cards went through its GLSL corner shader
    // (CardRoundedCornerShaderStage, radius 40), whose corner is an ellipse
    // of 0.9 % of the window's width by 2.7 % (2.2 % upright) of its height,
    // going by the shader's source. What a TouchPad shows is tighter still:
    // in card view (27 Dec 2026, webOS CE) the corners of the centre card, at
    // a scale of 0.51, and of the one beside it are cut by 2 to 3 screen
    // pixels, about 5 window pixels. 0.8 grid units, 4 px on screen there,
    // is the nearest; 1.2 came to 6.
    property real cornerRadius: Settings.tabletUi ? Units.gu(0.8) : Units.gu(2.5)

    signal currentCardChanged();

    focus: true
    Keys.forwardTo: cardGroupListViewInstance

    WindowModel {
        id: cardsModel
        surfaceSource: compositorInstance.surfaceModel
        windowType: "_WEBOS_WINDOW_TYPE_CARD"
        // Same exclusion as CardGroupModel: a window exhibition mode is
        // hosting is not a card.
        acceptFunction: "acceptCard"

        function acceptCard(surfaceItem) {
            return surfaceItem.type === "_WEBOS_WINDOW_TYPE_CARD" &&
                   !ExhibitionState.isExhibitionWindow(surfaceItem);
        }

        property int exhibitionRevision: ExhibitionState.revision
        onExhibitionRevisionChanged: {
            cardsModel.locked = true;
            cardsModel.locked = false;
        }

        onRowsAboutToBeRemoved: (index, first, last) => {
            if( !cardViewItem.keepCurrentCardMaximized &&
                cardsModel.get(last).userData.windowState !== WindowState.Carded ) cardViewItem.setCurrentCardState(WindowState.Carded);
        }
    }

    CardGroupListView {
        id: cardGroupListViewInstance
        objectName: "cardGroupListView"

        anchors.fill: cardViewItem
        maximizedCardTopMargin: cardViewItem.maximizedCardTopMargin
        isCardedViewActive: cardViewItem.state === "cardList"
        launcherShown: cardViewItem.launcherShown
        quickLaunchUp: cardViewItem.quickLaunchUp

        loadingCardShown: cardLoading.loadingCard !== null && !cardLoading.minimized

        onCardRemove: (window, pulledDown) => { cardViewItem.removeCard(window, pulledDown); }
        onCardStretched: if( cardViewItem.upsideDown ) cardStretchSound.play()
        onLoadingCardReplaced: (loadingCard, window) => {
            cardViewItem.__handOverAppInfo(loadingCard, window);
            cardLoading.replaced(loadingCard, window);
        }
        onCardSelect: (window) => {
            setCurrentCard(window);
            setCurrentCardState(cardViewItem.__openState(window));
        }
        onCurrentCardChanged: {
            if( cardViewItem.keepCurrentCardMaximized ) setCurrentCardState(WindowState.Maximized);
            cardViewItem.currentCardChanged();
        }
    }

    function currentActiveWindow() {
        return cardGroupListViewInstance.currentActiveWindow();
    }

    // The card an application launched from the shell loads into.
    CardLoading {
        id: cardLoading
        appLifeEvents: cardViewItem.appLifeEvents
        compositorInstance: cardViewItem.compositorInstance
        windowManagerInstance: cardViewItem.windowManagerInstance
        gestureArea: cardViewItem.gestureAreaInstance
        cardView: cardViewItem
    }

    //! The shell launched appId (the launcher, the launch bar, a hardware key).
    function expectLaunch(appId) {
        cardLoading.expectLaunch(appId);
    }

    //! The application a loading card is shown or about to be shown for, or "".
    readonly property string loadingAppId: cardLoading.loadingAppId

    Component {
        id: loadingCardComponent
        LoadingCardWindow {}
    }

    //! Put a loading card for appId in the middle of the card view, below
    //! the screen (CardLoading slides it in). Returns it.
    function addLoadingCard(appId, splashBackground) {
        // The new application wins over a card left open under the launcher:
        // that one goes back into the stack rather than being opened again
        // beside the loading card, where it stayed open at full size.
        behindLauncher = null;
        if( state !== "cardList" )
            windowManagerInstance.switchToCardView();

        var loadingCard = loadingCardComponent.createObject(cardViewItem, { "appId": appId,
                                                                           "splashBackground": splashBackground,
                                                                           "visible": false });
        var wrapper = Qt.createComponent("CardWindowWrapper.qml").createObject(cardViewItem, { "cardView": cardViewItem });
        wrapper.setWrappedWindow(loadingCard);
        loadingCard.visible = true;
        wrapper.loadingOffset = 1;
        cardGroupListViewInstance.addLoadingCard(loadingCard);
        return loadingCard;
    }

    // While an application loads, a press anywhere on the card view
    // minimizes it, as on LunaSysMgr (PreparingState and LoadingState::
    // mousePressEvent): its card stays in the stack, and the press goes no
    // further.
    MouseArea {
        objectName: "loadingPressArea"
        anchors.fill: cardGroupListViewInstance
        z: 1
        enabled: cardLoading.loadingAppId.length > 0 && !cardLoading.minimized &&
                 cardViewItem.state === "cardList"
        onPressed: cardLoading.minimize()
    }

    /*!
     * When a hardware key last sent the shell to the card view
     * (leaveApplication()). A finger on a capacitive Home key under the
     * screen can be seen by the gesture area too, as Launcher's
     * lastHardwareKeyToggleAt has it for a swipe up: its tap comes some
     * 70-90 ms after the key, finds the card the key just put in the stack,
     * and would open it again. A tap that soon after the key is the same
     * press, and is not acted on.
     */
    property real leftApplicationAt: 0
    readonly property int keyThenTapWindowMs: 500

    //! Going home: an application left open under the launcher is not opened
    //! again, nor is one that is still starting - whether its loading card
    //! is there yet or SAM has still to say that it starts.
    function leaveApplication() {
        behindLauncher = null;
        leftApplicationAt = Date.now();
        cardLoading.minimize();
        cardLoading.minimizeExpected();
    }

    //! A loading card was minimized: its window, taking its place, stays a
    //! card there instead of being opened.
    function keepCarded(window) {
        cardGroupListViewInstance.keepCarded = window;
    }

    //! Take a loading card out of the stack and away.
    function removeLoadingCard(loadingCard) {
        cardGroupListViewInstance.removeLoadingCard(loadingCard);
        __dropLoadingCard(loadingCard);
    }

    //! The wrapper of a loading card that is no longer in the stack, and the
    //! card itself unless its splash is fading over the application's card.
    function __dropLoadingCard(loadingCard) {
        var wrapper = loadingCard.userData;
        if( wrapper ) {
            loadingCard.setUserData(null);
            wrapper.setWrappedWindow(null);
            wrapper.destroy();
        }
        if( !loadingCard.fading )
            loadingCard.destroy();
    }

    function isCurrentCardActive() {
        var lCurrentActiveWindow = cardGroupListViewInstance.currentActiveWindow();

        return (lCurrentActiveWindow && lCurrentActiveWindow.userData &&
                lCurrentActiveWindow.userData.windowState !== WindowState.Carded);
    }

    // LunaSysMgr played "appclose" whenever a card was thrown away
    // (CardWindowManager, lunaSystemSoundAppClose).
    FeedbackSound { id: appCloseSound; soundName: "appclose" }
    // A card pulled down had its own two sounds, only with the screen upside
    // down (CardWindowManager::playAngryCardSounds).
    FeedbackSound { id: cardStretchSound; soundName: "carddrag" }
    FeedbackSound { id: cardReleaseSound; soundName: "birdappclose" }
    //! The screen is held upside down
    property bool upsideDown: false

    function closeSound(pulledDown) {
        return pulledDown && upsideDown ? cardReleaseSound : appCloseSound;
    }

    function removeCard(window, pulledDown) {
        console.log("CardView.removeCard(" + window +"): calling closeWindow");
        compositorInstance.closeWindow(window);
        closeSound(pulledDown).play();
    }

    function setCurrentCard(window) {
        var lCurrentActiveWindow = currentActiveWindow();

        if( lCurrentActiveWindow === window ) return;

        // First, put the previously current card into card mode
        setCurrentCardState(WindowState.Carded);

        // Then make the change
        __setCurrentActiveWindow(window);
    }

    function setCurrentCardState(windowState) {
        // Asked for a state: the card under the launcher is not put back
        behindLauncher = null;
        var lCurrentActiveWindow = cardViewItem.currentActiveWindow();

        // A loading card stays in the stack until its window takes its place.
        // A minimized one opened again has its window opened when it comes.
        if( lCurrentActiveWindow && lCurrentActiveWindow.loadingCard ) {
            if( windowState !== WindowState.Carded )
                cardLoading.resume();
            return;
        }
        if( !lCurrentActiveWindow ) {
            // no active window, force return to card view
            windowManagerInstance.switchToCardView();
            return;
        }

        if( windowState === WindowState.Carded ) {
            if( state !== "cardList" )
                windowManagerInstance.switchToCardView();
            else
                __setToCard(lCurrentActiveWindow);
        }
        else if( windowState === WindowState.Maximized ) {
            if( state !== "maximizedCard" )
                windowManagerInstance.switchToMaximize(lCurrentActiveWindow);
            else
                __setToMaximized(lCurrentActiveWindow);
        }
        else if( windowState === WindowState.Fullscreen ) {
            if( state !== "fullscreenCard" )
                windowManagerInstance.switchToFullscreen(lCurrentActiveWindow);
            else
                __setToFullscreen(lCurrentActiveWindow);
        }
    }

    // A window that outlives its app's process comes forward when the app is
    // launched again. Waydroid's hwcomposer owns the windows of Android apps:
    // the webOS app behind such a card is only a launcher script, so launching
    // it again starts a new process while the old card stays - and an
    // xdg_shell client has no set_state to raise itself with, the way WAM
    // raises a web app's card. The launch went through, and the card and the
    // Android app with it sat there in the stack.
    //
    // SAM's "launch" life event means a new process. A running web app that is
    // launched again gets no such event, and a native app's window goes when
    // its process does, so a card that already carries the app id here can
    // only be one of these windows. focusApplication() returns false when there
    // is no card, which is the case for every other launch.
    Connections {
        target: cardViewItem.appLifeEvents
        ignoreUnknownSignals: true

        function onAppLifeEventsChanged(appId, event) {
            if (event === "launch" && appId)
                cardViewItem.focusApplication(appId);
        }
    }

    function focusApplication(appId) {
        if (typeof appId === 'undefined' || appId.length === 0)
            return false;

        /* Focusing the launcher app isn't possible as it's not handled like other
         * windows so we have to reject this here. One case where this will happen
         * is when the app menu for the launcher app should be shown but in that case
         * the launcher app should already have the focus so nothing left to for us */
        if (appId === "com.palm.launcher")
            return false;

        // Nothing to do when it is already open - but a carded card can be
        // the current one too, and that still has to come out of the stack.
        if (getAppIdForFocusApplication() === appId && isCurrentCardActive())
            return true;

        var window=null;
        var i=0;
        for(i=0; i<cardsModel.count;i++) {
            window = cardsModel.get(i)
            if(window && window.appId === appId) {
                setCurrentCard(window);
                setCurrentCardState(__openState(window));
                return true;
            }
        }

        return false;
    }

    //! Whether appId has a card, carded or not.
    function hasCard(appId) {
        for (var i = 0; i < cardsModel.count; i++) {
            var window = cardsModel.get(i);
            if (window && window.appId === appId)
                return true;
        }
        return false;
    }

    /*!
     * Open the card appId already has, for a launch of it - a tap on its
     * notification, or on its icon - and say whether there was one.
     *
     * The launcher went to the card view first and left the opening to the
     * application: WAM raises its window, which comes back here as
     * fullscreenRequested. WAM only does that for a window it believes is not
     * open, so for the card that was open until the launcher put it away, the
     * raise went out before WAM had heard it was minimized and asked for
     * nothing (Q25, a Messaging toast tapped over Messaging): the card stayed
     * in the stack, a back swipe did nothing, and the next key typed went to
     * Just Type.
     *
     * No card, or only a loading one, is left to the launch as before: the
     * window opens its own card when it is mapped.
     */
    function openCardForLaunch(appId) {
        if (!appId || appId === cardLoading.loadingAppId || !hasCard(appId))
            return false;
        return focusApplication(appId);
    }

    function getAppIdForFocusApplication() {
        var lCurrentActiveWindow = currentActiveWindow();

        if (!lCurrentActiveWindow)
            return null;
        return lCurrentActiveWindow.appId;
    }

    function enableFullScreenMode(appId, enableFS) {
        var window=null;
        var i=0;
        for(i=0; i<cardsModel.count;i++) {
            window = cardsModel.get(i)
            if(window && window.appId === appId)
                return setFullScreenMode(window, enableFS);
        }

        return false;
    }

    // Whether a card covers the whole screen, status bar included, whenever
    // it is open; a carded window keeps it for when it is opened again.
    // Asked for by the app through the "LuneOS_fullscreen" window property
    // (CardWindowWrapper) or enableFullScreenMode() above.
    function setFullScreenMode(window, enableFS) {
        if (!window || !window.userData)
            return false;

        if (window.userData.isFullScreenMode === enableFS)
            return true;

        window.userData.isFullScreenMode = enableFS;
        if (enableFS && window.userData.windowState === WindowState.Maximized)
            windowManagerInstance.switchToFullscreen(window);
        else if (!enableFS && window.userData.windowState === WindowState.Fullscreen)
            windowManagerInstance.switchToMaximize(window);
        return true;
    }

    state: "cardList"
    states: [
        State {
            name: "cardList";
            PropertyChanges { target: cardGroupListViewInstance; interactiveList: true }
            StateChangeScript {
                script: {
                    var lCurrentActiveWindow = cardViewItem.currentActiveWindow();
                    if( lCurrentActiveWindow )
                        __setToCard(lCurrentActiveWindow);
                    __cardTheOthers(lCurrentActiveWindow);
                }
            }
        },
        State {
            name: "maximizedCard";
            PropertyChanges { target: cardGroupListViewInstance; interactiveList: false }
            StateChangeScript {
                script: {
                    var lCurrentActiveWindow = cardViewItem.currentActiveWindow();
                    if( lCurrentActiveWindow ) {
                        __setToMaximized(lCurrentActiveWindow);
                    }
                }
            }
        },
        State {
            name: "fullscreenCard";
            PropertyChanges { target: cardGroupListViewInstance; interactiveList: false }
            StateChangeScript {
                script: {
                    var lCurrentActiveWindow = cardViewItem.currentActiveWindow();
                    if( lCurrentActiveWindow ) {
                        __setToFullscreen(lCurrentActiveWindow);
                    }
                }
            }
        }
    ]

    // The lockscreen is transparent in the middle, so the card view must stay
    // hidden while the screen is locked even if a card is opened, focused or
    // closed in the meantime; on unlock the lockscreen replays the last
    // switchTo* signal, which makes the card view visible again.
    function __showCardView() {
        cardViewItem.visible = !windowManagerInstance.isScreenLocked();
    }

    Connections {
        target: windowManagerInstance
        function onSwitchToMaximize(window) {
            gestureAreaConnections.target = gestureAreaInstance
            cardViewItem.state = "maximizedCard"
            __showCardView();
        }
        function onSwitchToFullscreen(window) {
            gestureAreaConnections.target = gestureAreaInstance
            cardViewItem.state = "fullscreenCard"
            __showCardView();
        }
        function onSwitchToCardView() {
            gestureAreaConnections.target = gestureAreaInstance
            // The launcher closed over an open card: it is opened again, once
            // everyone else has heard of the card view.
            var open = cardViewItem.behindLauncher;
            cardViewItem.behindLauncher = null;
            if( open && cardViewItem.__isStillOpen(open) ) {
                Qt.callLater(cardViewItem.__reopenFromLauncher, open);
                __showCardView();
                return;
            }
            cardViewItem.state = "cardList"
            __showCardView();
        }
        function onSwitchToLauncherView() {
            gestureAreaConnections.target = null
            // An open card stays open under the launcher, without the keyboard
            if( cardViewItem.isCurrentCardActive() ) {
                cardViewItem.behindLauncher = cardViewItem.currentActiveWindow();
                cardViewItem.behindLauncher.userData.loseFocus();
            }
            else {
                cardViewItem.state = "cardList"
            }
            __showCardView();
        }
        function onSwitchToLockscreen() {
            gestureAreaConnections.target = null
            cardViewItem.visible = false;
        }
        function onSwitchToDockMode() {
            gestureAreaConnections.target = gestureAreaInstance
            cardViewItem.state = "cardList"
            cardViewItem.visible = false;
        }
    }

    ///////// gesture area management ///////////
    Connections {
        id: gestureAreaConnections
        target: gestureAreaInstance
        function onTapGesture() {
            // The Home key's own press, seen by the gesture area as well
            if( Date.now() - cardViewItem.leftApplicationAt < cardViewItem.keyThenTapWindowMs )
                return;
            if( 0 === windowManagerInstance.nbRegisteredTapActionsBeforeTap ) {
                // An application loading is minimized, and one minimized is
                // opened again, as LunaSysMgr's Home key did.
                if( cardLoading.loadingAppId.length > 0 && !cardLoading.minimized ) {
                    cardLoading.minimize();
                    return;
                }
                if( cardViewItem.isCurrentCardActive() ) {
                    cardViewItem.setCurrentCardState(WindowState.Carded);
                }
                else {
                    cardViewItem.setCurrentCardState(cardViewItem.__openState(cardViewItem.currentActiveWindow()));
                }
            }
        }
        function onSwipeUpGesture(modifiers) {
            if( cardViewItem.isCurrentCardActive() ) {
                cardViewItem.setCurrentCardState(WindowState.Carded);
            }
        }
        // Down into the gesture area opens the card in the middle of the
        // card view again, as on LunaSysMgr (Key_CoreNavi_SwipeDown in
        // SystemUiController::handleKeyEvent, webOS 2.2.4 and LunaCE).
        function onSwipeDownGesture(modifiers) {
            if( cardViewItem.visible && !cardViewItem.isCurrentCardActive() &&
                cardViewItem.currentActiveWindow() ) {
                cardViewItem.setCurrentCardState(cardViewItem.__openState(cardViewItem.currentActiveWindow()));
            }
        }
        /*
        function onSwipeRightGesture(modifiers) {
            if( cardViewItem.isCurrentCardActive() ) {
                var seat = compositor.defaultSeat
                // 0xE0E3 comes from https://github.com/webOS-ports/luna-next/blob/master/plugins/compositor/eventtype.cpp#L33
                seat.sendKeyEvent(0xE0E3, true);
                seat.sendKeyEvent(0xE0E3, false);
            }
        }
        */
    }

    // Back, whenever the gestures are the card view's. By target, not enabled:
    // a back that closes the launcher gives them back to the card view while
    // the signal is still being delivered, and must not reach the card too.
    Connections {
        target: gestureAreaConnections.target ? windowManagerInstance : null
        function onBackAction(modifiers) {
            if( cardViewItem.isCurrentCardActive() ) {
                var seat = compositor.defaultSeat
                seat.sendKeyEvent(Qt.Key_Escape, true);
                seat.sendKeyEvent(Qt.Key_Escape, false);
            }
        }
    }

    ///////// private section //////////
    Connections {
        target: compositorInstance
        function onSurfaceMapped(window) {
            __handleWindowAdded(window);
        }
//        function onWindowRaised(window) {
//            cardViewItem.setCurrentCard(window);
//            cardViewItem.setCurrentCardState(WindowState.Maximized);
//        }
        function onSurfaceUnmapped(window) {
            __handleWindowRemoved(window);
        }
    }

    function __handleWindowAdded(window) {
        if( window.type === "_WEBOS_WINDOW_TYPE_CARD" ) {
            // Create the window container
            var windowWrapperComponent = Qt.createComponent("CardWindowWrapper.qml");
            var windowWrapper = windowWrapperComponent.createObject(cardViewItem, {"x": gestureAreaInstance.x + gestureAreaInstance.width/2,
                                                                                   "y": gestureAreaInstance.y,
                                                                                   "cardView": cardViewItem});
            // The application's loading card asked for its app info already.
            var handed = __handedAppInfo;
            if( handed && handed.window === window ) {
                __handedAppInfo = null;
                windowWrapper.takeAppInfo(handed.appId, handed.info);
            }
            // Bind the container with its app window
            windowWrapper.setWrappedWindow(window);
            cardGroupListViewInstance.wrapperCount++;
        }
    }

    function __handleWindowRemoved(window) {
        if( window.type === "_WEBOS_WINDOW_TYPE_CARD" ) {
            var windowWrapper = window.userData;
            if( !!windowWrapper ) {
                windowWrapper.setWrappedWindow(null);
                windowWrapper.destroy();
            }
        }
    }

    // Tell the client which state its window is in.
    //
    // WindowState here is this shell's own enum and lives entirely in QML;
    // setting it moves the card and says nothing to the application. The
    // surface item carries a separate Qt::WindowState that does reach the
    // client - WebAppWayland::StateChanged() turns it into OnStageActivated or
    // OnStageDeactivated, which is where Enyo's onWindowActivated,
    // onWindowDeactivated, onWindowShown and onWindowHidden come from
    // (luneos-testing#13).
    //
    // Minimized also means "off screen" to WAM, which suspends the page for it,
    // and a suspended card paints nothing. WAM is told once, for this shell as
    // a whole, that a deactivated window stays on screen -
    // WAM_SHELL_KEEPS_DEACTIVATED_WINDOWS_SHOWN in webapp-mgr.sh - so nothing
    // has to be arranged per window here.
    //
    // Saying it per window was tried and does not work: the state is also
    // written by WebOSCompositorBase/views/FullscreenView.qml, so a window can
    // be minimized by a path this shell never sees, and the appId a per-window
    // call needs arrives asynchronously, after a window can already have been
    // deactivated. Every ordering left a card that was still on screen with a
    // suspended page behind it.
    // A window is taking the stage, so every other card has lost it. Tell those
    // clients, or their window state stays at fullscreen from whenever they last
    // held it - and WAM's SetWindowHostState() does nothing when the state is
    // unchanged, so the next "launch" of such an app sends no set_state at all
    // and the request dies before it reaches the compositor.
    //
    // Every other card rather than just the outgoing one: the shell is not the
    // only way a card leaves the stage, and on a fresh compositor there is no
    // previous card recorded at all, so tracking one window would never
    // bootstrap.
    function __clearStage(incoming) {
        for( var i = 0; i < cardsModel.count; i++ ) {
            var w = cardsModel.get(i);
            if( w && w !== incoming )
                __publishWindowState(w, Qt.WindowMinimized);
        }
    }

    // Only the card in the middle of the stack can be open. Opening a card
    // or going back to the card view acts on that card alone, so a card left
    // open when something else became the middle one - the stack moved
    // under it - stayed open: drawn at full size beside the middle group,
    // reaching down behind the launch bar, and nothing put it back.
    function __cardTheOthers(keep) {
        for( var i = 0; i < cardsModel.count; i++ ) {
            var w = cardsModel.get(i);
            if( w && w !== keep && w.userData && w.userData.windowState !== WindowState.Carded )
                __setToCard(w);
        }
    }

    function __publishWindowState(window, state) {
        if (!window || window.loadingCard || typeof window.state === "undefined")
            return;
        if (window.state !== state)
            window.state = state;
    }

    function __setToMaximized(window) {
        if( window.loadingCard ) return;
        __clearStage(window);
        __cardTheOthers(window);
        // set the card as the active one
        __setCurrentActiveWindow(window);
        window.userData.takeFocus();
        window.userData.askAppInfo();   // if an earlier ask failed

        // switch the state to maximized
        window.userData.windowState = WindowState.Maximized;
        __publishWindowState(window, Qt.WindowMaximized);
        stageWindow = window;
        if( !!window )
            window.changeSize(Qt.size(cardViewItem.width, cardViewItem.height - maximizedCardTopMargin));
    }
    function __setToFullscreen(window) {
        if( window.loadingCard ) return;
        __clearStage(window);
        __cardTheOthers(window);
        // set the card as the active one
        __setCurrentActiveWindow(window);
        window.userData.takeFocus();
        window.userData.askAppInfo();   // if an earlier ask failed

        // switch the state to fullscreen
        window.userData.windowState = WindowState.Fullscreen;
        __publishWindowState(window, Qt.WindowFullScreen);
        stageWindow = window;
        if( !!window )
            window.changeSize(Qt.size(cardViewItem.width, cardViewItem.height));
    }
    function __setToCard(window) {
        // switch the state to card
        window.userData.loseFocus();
        window.userData.windowState = WindowState.Carded;
        // Carded is Minimized to the client: it no longer holds the stage. It
        // is still on screen in the card view, hence the true.
        __publishWindowState(window, Qt.WindowMinimized);
        if (stageWindow === window)
            stageWindow = null;
    }

    function __isStillOpen(window) {
        return !!window && window === currentActiveWindow() && !!window.userData &&
               window.userData.windowState !== WindowState.Carded;
    }
    function __reopenFromLauncher(window) {
        // Nothing else happened to it in the meantime
        if( behindLauncher || !__isStillOpen(window) )
            return;
        if( window.userData.windowState === WindowState.Fullscreen ) {
            windowManagerInstance.switchToFullscreen(window);
            __setToFullscreen(window);
        }
        else {
            windowManagerInstance.switchToMaximize(window);
            __setToMaximized(window);
        }
    }

    // The state a card opens in: maximized, or fullscreen if its app asked.
    function __openState(window) {
        return (window && window.userData && window.userData.isFullScreenMode) ? WindowState.Fullscreen
                                                                               : WindowState.Maximized;
    }

    function __setCurrentActiveWindow(window) {
        cardGroupListViewInstance.setCurrentActiveWindow(window);
    }
}
