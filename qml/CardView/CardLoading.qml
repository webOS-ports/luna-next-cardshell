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

import QtQuick 2.0
import LunaNext.Common 0.1

import "../AppTweaks"
import "../DockMode"

/*
 * The card an application loads into: LunaSysMgr's CardWindow and
 * CardLoading, in webOS 2.2.4 and 3.0.5 alike.
 *
 * LunaSysMgr put the application's card in the stack before the application
 * had drawn anything:
 *   - 150 ms after the launch (cardPrepareAddDuration) the card became the
 *     active one, in a group of its own after the group in the middle, just
 *     off the bottom of the screen; the other groups slid aside for it
 *     (prepareAddWindow, prepareAddWindowSibling, setActiveCardOffScreen).
 *   - An application that drew within another 750 ms (cardAddMaxDuration)
 *     was opened from there; no loading card was ever seen.
 *   - Otherwise the card slid up into its place in the stack, over 300 ms
 *     (cardSlideDuration, OutQuart), and waited there with the splash
 *     (addWindowTimedOutNormal), until the window was opened from it and
 *     the splash cross-faded away (CardLoading::finish).
 *   - A press on the card view meanwhile, the gesture area's tap or swipe
 *     up, or the launcher coming up, minimized the application instead
 *     (PreparingState and LoadingState::mousePressEvent, SystemUiController
 *     ::handleKeyEvent, slotLauncherShown): its card stayed in the stack as
 *     any other, with the splash, and its window came up in it as a card.
 * Here the card slides up as soon as it is in the stack (slideInInterval
 * 0, not 750): on a Pre3 applications took seconds to draw and the card was
 * nearly always seen, while on today's phones their windows are up within
 * 550-750 ms of the launch (brax3), and the legacy wait would hide the card
 * every time. For the same reason the splash stays over the application's
 * card until minimumShown after the loading card came, and only then fades:
 * a window that is up at once would take it away before it could be seen.
 * Here a window only exists once it is mapped, so a LoadingCardWindow holds
 * its place until then and the window takes it over (CardGroupModel).
 *
 * When: SAM sends a "splash" life event for every application process it
 * starts, and only then - launching one that is already running is a
 * relaunch, which raises its card and sends no splash. Most starts have
 * no-one waiting for them (services and applications luna-appmanager starts
 * in the background at boot, an application started by another), so a card
 * is shown only when the shell itself launched the application, from the
 * launcher, the launch bar or a hardware key (expectLaunch()).
 *
 * SAM's showSplash cannot tell those apart: on LuneOS it is true for the
 * Phone, Email, Calendar and Messaging processes luna-appmanager starts at
 * boot ("launchedAtBoot"), and false only for the launcher and the status
 * bar (seen on the Q25).
 *
 * The card goes, with nothing put in its place, when the application turns
 * out to run without a window (SAM's "background" right after a launch is a
 * hidden launch) or stops, on the lock screen and dock mode, when the
 * application is in the foreground without a window having taken the card's
 * place, and after giveUpInterval: LunaSysMgr waited for ever, for a window
 * that was sure to come.
 */
Item {
    id: cardLoading

    property QtObject appLifeEvents
    property QtObject compositorInstance
    property Item windowManagerInstance
    property Item gestureArea
    // The card view: hasCard(), addLoadingCard(), removeLoadingCard().
    property Item cardView

    // How long a launch from the shell waits for SAM's "splash" event: longer
    // than any bus round trip, short enough that a launch that failed, or
    // only raised a running application, is not still remembered when the
    // application is next started by something else.
    property int expectInterval: 10000
    property int prepareInterval: 150    // cardPrepareAddDuration
    // LunaSysMgr's cardAddMaxDuration was 750; see above.
    property int slideInInterval: 0
    property int slideDuration: 300      // cardSlideDuration
    property int settleDuration: 300     // a card's way to maximized here
    property int minimumShown: 900       // see above; not in LunaSysMgr
    property int foregroundGrace: 1000
    property int giveUpInterval: 20000
    //! What the lock screen does to a card that is loading. webOS 2.2.4
    //! (phones) let the application go on loading behind the lock, and its
    //! window opened there as ever: only a maximized card was told of the
    //! lock (CardWindowManager::focusMaximizedCardWindow). LunaCE (tablets)
    //! sent the lock to the loading state too, whose base handler minimized
    //! the application (minimizeActiveWindow), and its window came up as a
    //! card.
    property bool minimizeOnLock: Settings.tabletUi

    // The application whose card is pending or shown, or "".
    readonly property string loadingAppId: __appId
    // Its card, once it is in the stack.
    readonly property Item loadingCard: __card
    // Whether the card is in its place in the stack, or on its way there.
    readonly property bool showing: !!__card && !!__card.userData && __card.userData.loadingOffset < 1
    //! The user went elsewhere while it loaded: its card stays a card in the
    //! stack, and so does its window when it comes (minimize()).
    readonly property bool minimized: __minimized

    property string __appId: ""
    property string __splashBackground: ""
    property bool __minimized: false
    property Item __card: null
    property real __cardAt: 0
    // Cards whose splash is held or fading over their application's card:
    // nothing else refers to them, and the JS collector takes such objects
    // (seen in the tests), which would end the splash early.
    property var __fadingCards: []
    property var __expected: []

    function expectLaunch(appId) {
        if (!appId || appId.length === 0)
            return;
        var now = Date.now();
        var expected = __expected.filter(function (e) {
            return e.appId !== appId && now - e.at < cardLoading.expectInterval;
        });
        expected.push({ "appId": appId, "at": now });
        __expected = expected;
    }

    // The launch of appId the shell made lately, or null; forgets it either
    // way.
    function __takeExpected(appId) {
        var now = Date.now();
        var found = null;
        __expected = __expected.filter(function (e) {
            if (e.appId === appId) {
                if (!found && now - e.at < cardLoading.expectInterval)
                    found = e;
                return false;
            }
            return now - e.at < cardLoading.expectInterval;
        });
        return found;
    }

    //! minimized: the user went elsewhere before SAM said it was starting
    //! (minimizeExpected()).
    function begin(appId, splashBackground, minimized) {
        if (!appId || appId.length === 0)
            return;
        if (cardView && cardView.hasCard(appId))
            return;
        if (ExhibitionState.owns(appId))
            return;
        if (windowManagerInstance && windowManagerInstance.isScreenLocked())
            return;

        cancel();
        __appId = appId;
        __minimized = minimized === true;
        // SAM gives the application's folder when it has no splash
        // background: file:///usr/palm/applications/<id>/
        var background = splashBackground || "";
        __splashBackground = background.length > 0 && background[background.length - 1] !== '/' ? background : "";

        prepareTimer.restart();
        giveUpTimer.restart();
    }

    //! The user pressed the card view, or went to the launcher or the
    //! gesture area, while the card loaded: LunaSysMgr minimized the
    //! application then, and its window came up as a card in the stack.
    function minimize() {
        if (__appId.length > 0)
            __minimized = true;
    }

    //! As minimize(), for the launches SAM has not announced yet: between
    //! the launch request and its "splash" event there is nothing loading
    //! to minimize, and the card then came up and opened over the card view
    //! the user had just asked for. Their cards start minimized.
    function minimizeExpected() {
        __expected = __expected.map(function (e) {
            return { "appId": e.appId, "at": e.at, "minimized": true };
        });
    }

    //! Opened from the stack again: its window is opened when it comes.
    function resume() {
        __minimized = false;
    }

    // Nothing is coming: take the card away.
    function cancel() {
        if (__appId.length === 0)
            return;
        var card = __card;
        __stop();
        if (card && cardView)
            cardView.removeLoadingCard(card);
    }

    //! The application's window took the place of card in the stack
    //! (CardGroupModel); the card view opens it from there.
    function replaced(card, window) {
        if (card !== __card)
            return;
        var shownFor = Date.now() - __cardAt;
        // Minimized: the window stays a card where the loading card was.
        if (__minimized && cardView)
            cardView.keepCarded(window);
        __stop();
        __handOver(card, window, 0, Math.max(0, minimumShown - shownFor));
    }

    function __stop() {
        __appId = "";
        __minimized = false;
        __card = null;
        prepareTimer.stop();
        slideInTimer.stop();
        slideIn.stop();
        foregroundTimer.stop();
        giveUpTimer.stop();
    }

    //! The card view made window's wrapper: if a loading card waits for it,
    //! hand over now, before it is seen. Found by the timer a moment later,
    //! the window was up in its place, blank, before it went below the screen.
    function wrapperMade(window) {
        if (!handOverRetry.running || handOverRetry.window !== window)
            return;
        handOverRetry.stop();
        __handOver(handOverRetry.card, window, handOverRetry.tries, handOverRetry.hold);
    }

    // The window's wrapper can be made after the window is in the stack.
    function __handOver(card, window, tries, hold) {
        var wrapper = window ? window.userData : null;
        if (!wrapper) {
            if (window && tries < 50)
                handOverRetry.later(card, window, tries + 1, Math.max(0, hold - handOverRetry.interval));
            else
                cardView.__dropLoadingCard(card);
            return;
        }

        var offset = card.userData ? card.userData.loadingOffset : 1;
        // Still below the screen: opened from there, as LunaSysMgr opened a
        // card that had not been shown yet.
        if (offset > 0) {
            wrapper.loadingOffset = offset;
            settle.target = wrapper;
            settle.restart();
        }
        // Seen: the splash fades over the window. LunaSysMgr skipped the fade
        // for a card that was not on the screen (stopLoadingOverlay), as its
        // window had been drawn. Here one can be mapped before it is, and came
        // up blank white: the splash stays over it on its way up.
        if (offset >= 1)
            hold = Math.min(hold, settleDuration);
        if (window) {
            __fadingCards = __fadingCards.concat([card]);
            card.Component.destruction.connect(function() {
                cardLoading.__fadingCards = cardLoading.__fadingCards.filter(function(c) { return c && c !== card; });
            });
            card.fadeOver(wrapper, hold);
        }
        cardView.__dropLoadingCard(card);
    }

    Timer {
        id: handOverRetry
        interval: 10
        property Item card
        property Item window
        property int tries
        property int hold
        function later(c, w, t, h) { card = c; window = w; tries = t; hold = h; restart(); }
        onTriggered: cardLoading.__handOver(card, window, tries, hold)
    }

    Timer {
        id: prepareTimer
        interval: cardLoading.prepareInterval
        onTriggered: {
            if (cardLoading.__appId.length === 0 || !cardLoading.cardView)
                return;
            cardLoading.__card = cardLoading.cardView.addLoadingCard(cardLoading.__appId, cardLoading.__splashBackground);
            cardLoading.__cardAt = Date.now();
            // Not a Timer of interval 0: on the device that never fires (Q25).
            if (cardLoading.slideInInterval > 0)
                slideInTimer.restart();
            else
                cardLoading.__slideIn();
        }
    }

    Timer {
        id: slideInTimer
        interval: cardLoading.slideInInterval
        onTriggered: cardLoading.__slideIn()
    }

    function __slideIn() {
        if (!__card || !__card.userData)
            return;
        slideIn.target = __card.userData;
        slideIn.restart();
    }

    NumberAnimation {
        id: slideIn
        property: "loadingOffset"
        to: 0
        duration: AppTweaks.disableAnimations ? 0 : cardLoading.slideDuration
        easing.type: Easing.OutQuart
    }

    // A card opened before it was in its place gets there on the way.
    NumberAnimation {
        id: settle
        property: "loadingOffset"
        to: 0
        duration: AppTweaks.disableAnimations ? 0 : cardLoading.settleDuration
        easing.type: Easing.OutQuart
    }

    Timer {
        id: foregroundTimer
        interval: cardLoading.foregroundGrace
        onTriggered: cardLoading.cancel()
    }

    Timer {
        id: giveUpTimer
        interval: cardLoading.giveUpInterval
        onTriggered: {
            console.warn("CardLoading: " + cardLoading.__appId + " has shown no window, taking its card away");
            cardLoading.cancel();
        }
    }

    Connections {
        target: cardLoading.appLifeEvents
        ignoreUnknownSignals: true

        function onAppLifeEventsChanged(appId, event, title, showSpinner, showSplash, splashBackground) {
            if (!appId)
                return;

            if (event === "splash") {
                const expected = cardLoading.__takeExpected(appId);
                if (expected)
                    cardLoading.begin(appId, splashBackground, expected.minimized === true);
                return;
            }

            if (appId !== cardLoading.__appId)
                return;

            if (event === "foreground")
                foregroundTimer.restart();
            else if (event === "background" || event === "stop" || event === "close")
                cardLoading.cancel();
        }
    }

    // A window before there is a card for it: the application was quick, and
    // its card is added the ordinary way. (A card's appId can arrive after
    // the window is mapped, so a card with none yet counts.)
    Connections {
        target: cardLoading.compositorInstance
        ignoreUnknownSignals: true

        function onSurfaceMapped(window) {
            if (cardLoading.__card || cardLoading.__appId.length === 0)
                return;
            if (!window || window.type !== "_WEBOS_WINDOW_TYPE_CARD")
                return;
            if (!window.appId || window.appId === cardLoading.__appId) {
                // Minimized already: it stays a card, as a window that takes
                // a loading card's place does (replaced()).
                if (cardLoading.__minimized && cardLoading.cardView)
                    cardLoading.cardView.keepCarded(window);
                cardLoading.__stop();
            }
        }
    }

    Connections {
        target: cardLoading.windowManagerInstance
        ignoreUnknownSignals: true

        function onSwitchToLauncherView() { cardLoading.minimize(); }
        function onSwitchToLockscreen() { if (cardLoading.minimizeOnLock) cardLoading.minimize(); }
        function onSwitchToDockMode() { cardLoading.cancel(); }
    }

    Connections {
        target: cardLoading.gestureArea
        ignoreUnknownSignals: true

        // The tap is the card view's (CardView), which minimizes it.
        function onSwipeUpGesture(modifiers) { cardLoading.minimize(); }
    }

    // The splash icon (appinfo "splashicon", as legacy webOS apps have it)
    // and the launcher icon, both relative to the application's folder, from
    // the app info the card's wrapper asked for (CardWindowWrapper.appInfo).
    Connections {
        target: cardLoading.__card ? cardLoading.__card.userData : null
        ignoreUnknownSignals: true
        function onAppInfoChanged() { cardLoading.__showIcons(); }
    }
    on__CardChanged: __showIcons()

    function __showIcons() {
        var card = __card;
        var wrapper = card ? card.userData : null;
        if (!wrapper || wrapper.appInfoFor !== card.appId)
            return;
        var info = wrapper.appInfo;
        card.splashIcon = __appPath(info, info.splashicon || info.splashIcon);
        card.appIcon = __appPath(info, info.icon);
    }

    function __appPath(info, path) {
        if (!path || path.length === 0)
            return "";
        if (path[0] === '/' || path.indexOf("file:") === 0 || !info.folderPath)
            return path;
        return info.folderPath + "/" + path;
    }
}
