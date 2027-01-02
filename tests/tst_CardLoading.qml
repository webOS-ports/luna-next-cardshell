import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/DockMode"
import "../qml/WindowStateStub.js" as WindowState

/*
 * The card an application loads into (CardLoading), in the real card view:
 * when a launch gets one, where it goes in the stack, how it comes in, how
 * the application's window takes its place, and everything that takes it
 * away. Run against luneos-components' compositor mock; SAM is a stub with
 * the one signal of LS.applicationManager the card view listens to, and
 * getAppInfo is answered by the LunaService mock (an icon,
 * default-app-icon.png, and no splashicon).
 */
Item {
    id: root
    width: 480
    height: 800

    Compositor { id: compositor }

    QtObject {
        id: sam
        signal appLifeEventsChanged(string appId, string event, string title,
                                    bool showSpinner, bool showSplash, string splashBackground)
    }

    Item {
        id: windowManager
        property bool locked: false
        property int nbRegisteredTapActionsBeforeTap: 0
        signal switchToMaximize(Item window)
        signal switchToFullscreen(Item window)
        signal switchToCardView()
        signal switchToLauncherView()
        signal backAction(int modifiers)
        signal switchToLockscreen()
        signal switchToDockMode()
        function isScreenLocked() { return locked; }
    }

    Item {
        id: gestureStub
        signal tapGesture()
        signal swipeUpGesture(int modifiers)
        signal swipeLeftGesture(int modifiers)
    }

    CardView {
        id: cardView
        anchors.fill: parent
        compositorInstance: compositor
        gestureAreaInstance: gestureStub
        windowManagerInstance: windowManager
        appLifeEvents: sam
    }

    TestCase {
        id: testCase
        name: "CardLoading"
        when: windowShown

        readonly property string app: "org.test.loading"
        property int defaultSlideIn: -1
        property var defaultMinimizeOnLock: null

        function controller() {
            for (var i = 0; i < cardView.children.length; i++) {
                var c = cardView.children[i];
                if (c.hasOwnProperty("loadingAppId") && c.hasOwnProperty("slideInInterval"))
                    return c;
            }
            return null;
        }
        function listView() { return findChild(cardView, "cardGroupListView"); }
        function groups() { return listView().cardGroupModel; }
        function loadingCard() { return controller().loadingCard; }
        function offset() { return loadingCard().userData.loadingOffset; }

        function lifeEvent(appId, event, showSplash, splashBackground) {
            sam.appLifeEventsChanged(appId, event, "Test", false, showSplash === true, splashBackground || "");
        }

        // A launch from the shell, as SAM reports a new process for it.
        function launch(appId) {
            cardView.expectLaunch(appId);
            lifeEvent(appId, "splash");
            lifeEvent(appId, "launch");
        }

        function launchAndWaitForCard(appId) {
            launch(appId);
            tryVerify(function() { return loadingCard() !== null; }, 1000);
            return loadingCard();
        }

        function openWindow(appId) {
            compositor.createFakeWindow("DummyWindow", { id: appId });
            return compositor.surfaceModel.get(compositor.surfaceModel.count - 1).obj;
        }

        // An application that was already open, its card maximized.
        function openCard(appId) {
            var window = openWindow(appId);
            tryCompare(cardView, "state", "maximizedCard");
            tryVerify(function() { return cardView.currentActiveWindow() === window; });
            return window;
        }

        function init() {
            var c = controller();
            c.expectInterval = 10000;
            c.prepareInterval = 150;
            // Back to what the shell ships with, which some tests change.
            if (defaultSlideIn < 0)
                defaultSlideIn = c.slideInInterval;
            c.slideInInterval = defaultSlideIn;
            c.settleDuration = 300;
            c.minimumShown = 900;
            c.foregroundGrace = 1000;
            c.giveUpInterval = 20000;
            windowManager.locked = false;
            cardView.leftApplicationAt = 0;
            if (defaultMinimizeOnLock === null)
                defaultMinimizeOnLock = c.minimizeOnLock;
            c.minimizeOnLock = defaultMinimizeOnLock;
        }

        function cleanup() {
            controller().cancel();
            controller().__expected = [];
            while (compositor.surfaceModel.count > 0)
                compositor.closeWindow(compositor.surfaceModel.get(0).obj);
            windowManager.switchToCardView();
            ExhibitionState.releaseAll();
            tryCompare(groups(), "count", 0);
        }

        // ---- where and when the card comes ----

        function test_card_joins_the_stack_after_150ms() {
            launch(app);
            compare(cardView.loadingAppId, app);
            wait(80);
            compare(loadingCard(), null);
            tryVerify(function() { return loadingCard() !== null; }, 1000);
            compare(cardView.currentActiveWindow(), loadingCard());
            compare(cardView.state, "cardList");
            compare(groups().count, 1);
        }

        // In a group of its own after the one in the middle, as
        // prepareAddWindowSibling; an open card goes back into the stack.
        function test_card_goes_after_the_current_group() {
            var a = openCard("org.test.a");
            openCard("org.test.b");
            cardView.setCurrentCard(a);
            cardView.setCurrentCardState(WindowState.Maximized);
            tryCompare(cardView, "state", "maximizedCard");

            var card = launchAndWaitForCard(app);
            compare(cardView.state, "cardList");
            compare(a.userData.windowState, WindowState.Carded);
            compare(groups().count, 3);
            var pos = groups().find(card);
            compare(pos.group, groups().find(a).group + 1);
            compare(listView().listView.currentIndex, pos.group);
        }

        // Up into its place over cardSlideDuration as soon as it is in the
        // stack, not after LunaSysMgr's cardAddMaxDuration: applications are
        // up long before 750 ms now, and the card would never be seen.
        function test_card_slides_in_at_once() {
            var card = launchAndWaitForCard(app);
            tryVerify(function() { return offset() < 1 && offset() > 0; }, 200);
            verify(controller().showing);
            tryCompare(card.userData, "loadingOffset", 0, 1000);
        }

        // With the legacy wait, off the bottom of the screen until then.
        function test_card_slides_in_after_the_wait() {
            controller().slideInInterval = 750;
            var card = launchAndWaitForCard(app);
            compare(offset(), 1);
            verify(!controller().showing);
            wait(500);
            compare(offset(), 1);
            tryVerify(function() { return offset() < 1 && offset() > 0; }, 1000);
            verify(controller().showing);
            tryCompare(card.userData, "loadingOffset", 0, 1000);
        }

        // ---- the window takes its place ----

        function test_quick_application_gets_no_card() {
            launch(app);
            var window = openWindow(app);
            wait(300);
            compare(loadingCard(), null);
            compare(cardView.loadingAppId, "");
            tryCompare(cardView, "state", "maximizedCard");
            compare(cardView.currentActiveWindow(), window);
        }

        // Before it was shown: opened from below the screen. The splash stays
        // over the window on its way up, as it may not have drawn yet.
        function test_window_takes_the_card_place_before_it_shows() {
            controller().slideInInterval = 750;
            openCard("org.test.a");
            var card = launchAndWaitForCard(app);
            var slot = groups().find(card);

            var window = openWindow(app);
            compare(loadingCard(), null);
            compare(groups().count, 2);
            var pos = groups().find(window);
            compare(pos.group, slot.group);
            compare(pos.card, slot.card);
            verify(!groups().find(card));

            tryCompare(cardView, "state", "maximizedCard");
            compare(cardView.currentActiveWindow(), window);
            verify(!!findChild(window.userData, "loadingCardContent"));
            tryCompare(window.userData, "loadingOffset", 0, 1000);
            tryVerify(function() { return !findChild(window.userData, "loadingCardContent"); }, 2000);
        }

        // It comes up from where its loading card was, not from its slot.
        function test_window_comes_up_from_below_the_screen() {
            controller().slideInInterval = 750;
            controller().settleDuration = 1000;
            launchAndWaitForCard(app);
            var window = openWindow(app);
            tryVerify(function() { return !!window.userData; }, 1000);
            tryVerify(function() { return window.userData.loadingOffset > 0.5; }, 500);
            tryCompare(window.userData, "loadingOffset", 0, 2000);
        }

        // Once shown: the window is opened from the card and the splash
        // fades over it.
        function test_window_takes_the_card_place_after_it_shows() {
            var card = launchAndWaitForCard(app);
            tryCompare(card.userData, "loadingOffset", 0, 2000);

            var window = openWindow(app);
            compare(loadingCard(), null);
            tryVerify(function() { return !!window.userData; }, 1000);
            tryVerify(function() { return !!findChild(window.userData, "loadingCardContent"); }, 1000);
            compare(window.userData.loadingOffset, 0);
            tryCompare(cardView, "state", "maximizedCard");
            compare(cardView.currentActiveWindow(), window);
            tryVerify(function() { return !findChild(window.userData, "loadingCardContent"); }, 2000);
        }

        // A window that is up at once still shows the splash for
        // minimumShown after the card came, then the fade.
        function test_splash_stays_for_the_minimum_time() {
            var card = launchAndWaitForCard(app);
            // seen: a window that comes before the card's first frame on
            // the screen is opened from below the screen, with no splash
            tryVerify(function() { return !!card.userData && card.userData.loadingOffset < 1; }, 1000);
            var window = openWindow(app);
            tryVerify(function() { return !!window.userData && !!findChild(window.userData, "loadingCardContent"); }, 1000);
            var content = findChild(window.userData, "loadingCardContent");
            wait(500);
            compare(content.opacity, 1);
            tryVerify(function() { return !findChild(window.userData, "loadingCardContent"); }, 2000);
        }

        // Its card hidden for a moment (a delegate made again): the splash
        // stays until its time is up.
        function test_hiding_the_card_does_not_end_the_splash() {
            controller().minimumShown = 1500;
            launchAndWaitForCard(app);
            var window = openWindow(app);
            tryVerify(function() { return !!window.userData && !!findChild(window.userData, "loadingCardContent"); }, 1000);
            window.userData.visible = false;
            wait(50);
            window.userData.visible = true;
            wait(300);
            verify(!!findChild(window.userData, "loadingCardContent"));
            compare(findChild(window.userData, "loadingCardContent").opacity, 1);
        }

        // Closed while the splash is held over it: nothing is left behind.
        function test_closing_during_the_hold_leaves_nothing() {
            controller().minimumShown = 5000;
            var card = launchAndWaitForCard(app);
            var gone = false;
            card.Component.destruction.connect(function() { gone = true; });
            var window = openWindow(app);
            tryVerify(function() { return !!window.userData && !!findChild(window.userData, "loadingCardContent"); }, 1000);
            compositor.closeWindow(window);
            tryVerify(function() { return gone; }, 1000);
        }

        // A card's appId can arrive after its window is mapped.
        function test_window_without_app_id_takes_the_card() {
            launchAndWaitForCard(app);
            var window = openWindow("");
            compare(loadingCard(), null);
            tryCompare(cardView, "state", "maximizedCard");
            compare(cardView.currentActiveWindow(), window);
        }

        function test_other_application_window_leaves_the_card() {
            var card = launchAndWaitForCard(app);
            var other = openWindow("org.test.other");
            compare(loadingCard(), card);
            verify(groups().find(card));
            verify(groups().find(other));
        }

        // ---- a loading card is left alone ----

        // Not until its window is there.
        function test_card_cannot_be_opened_dragged_or_flicked() {
            var card = launchAndWaitForCard(app);
            tryCompare(card.userData, "loadingOffset", 0, 2000);

            cardView.setCurrentCardState(WindowState.Maximized);
            compare(cardView.state, "cardList");
            compare(card.userData.windowState, WindowState.Carded);

            card.userData.clicked();
            wait(50);
            compare(cardView.state, "cardList");

            verify(!listView().listView.interactive);
            verify(card.userData.loadingCard);
        }

        function test_card_is_not_told_window_states() {
            var card = launchAndWaitForCard(app);
            compare(card.state, "");
        }

        // ---- when there is no card ----

        // Started by something else: boot-time services, headless
        // applications, an application opened by another.
        function test_unrequested_start_gets_no_card() {
            lifeEvent(app, "splash");
            compare(cardView.loadingAppId, "");
            wait(300);
            compare(loadingCard(), null);
        }

        // LuneOS's SAM sets showSplash for the applications luna-appmanager
        // starts in the background at boot.
        function test_show_splash_alone_gets_no_card() {
            lifeEvent(app, "splash", true, "file:///usr/palm/applications/org.test.loading/");
            compare(cardView.loadingAppId, "");
        }

        function test_expectation_expires() {
            controller().expectInterval = 50;
            cardView.expectLaunch(app);
            wait(100);
            lifeEvent(app, "splash");
            compare(cardView.loadingAppId, "");
        }

        function test_old_expectations_are_dropped() {
            controller().expectInterval = 50;
            cardView.expectLaunch("org.test.a");
            wait(100);
            cardView.expectLaunch("org.test.b");
            compare(controller().__expected.length, 1);
            compare(controller().__expected[0].appId, "org.test.b");
        }

        function test_expectation_is_used_once() {
            launch(app);
            controller().cancel();
            lifeEvent(app, "splash");
            compare(cardView.loadingAppId, "");
        }

        function test_two_launches_both_count() {
            cardView.expectLaunch("org.test.a");
            cardView.expectLaunch("org.test.b");
            lifeEvent("org.test.a", "splash");
            compare(cardView.loadingAppId, "org.test.a");
            lifeEvent("org.test.b", "splash");
            compare(cardView.loadingAppId, "org.test.b");
        }

        // A Waydroid app's card outlives its launcher script; it is raised.
        function test_application_with_a_card_gets_none() {
            openCard(app);
            launch(app);
            compare(cardView.loadingAppId, "");
        }

        function test_exhibition_application_gets_none() {
            ExhibitionState.own(app);
            launch(app);
            compare(cardView.loadingAppId, "");
        }

        function test_locked_screen_gets_none() {
            windowManager.locked = true;
            launch(app);
            compare(cardView.loadingAppId, "");
        }

        // ---- what takes the card away ----

        function checkGone(card, what) {
            compare(loadingCard(), null, what);
            compare(cardView.loadingAppId, "", what);
            verify(!groups().find(card), what);
        }

        function test_hidden_launch_stop_and_close_take_it_away() {
            var events = ["background", "stop", "close"];
            for (var i = 0; i < events.length; i++) {
                var card = launchAndWaitForCard(app);
                lifeEvent(app, events[i]);
                checkGone(card, events[i]);
            }
        }

        function test_dock_mode_takes_it_away() {
            var card = launchAndWaitForCard(app);
            windowManager.switchToDockMode();
            checkGone(card, "dock mode");
        }

        // ---- the lock screen ----

        function test_the_lock_screen_minimizes_only_on_a_tablet() {
            compare(defaultMinimizeOnLock, Settings.tabletUi);
        }

        // A phone, as webOS 2.2.4: the application goes on loading behind
        // the lock, and its window opens.
        function test_behind_the_lock_screen_it_goes_on_and_opens() {
            controller().minimizeOnLock = false;
            var card = launchAndWaitForCard(app);
            windowManager.locked = true;
            windowManager.switchToLockscreen();
            compare(loadingCard(), card, "the card stays");
            compare(cardView.loadingAppId, app);
            verify(!controller().minimized, "minimized");

            var window = openWindow(app);
            compare(loadingCard(), null);
            tryVerify(function() { return !!window.userData; }, 1000);
            tryVerify(function() { return window.userData.windowState === WindowState.Maximized; }, 2000,
                      "the window did not open");
            compare(cardView.currentActiveWindow(), window);
        }

        // A tablet, as LunaCE: the lock minimizes it, and its window comes
        // up as a card.
        function test_the_lock_screen_minimizes_it_on_a_tablet() {
            controller().minimizeOnLock = true;
            var card = launchAndWaitForCard(app);
            windowManager.locked = true;
            windowManager.switchToLockscreen();
            verify(controller().minimized, "not minimized");
            compare(loadingCard(), card, "the card stays");
            verify(groups().find(card), "the card left the stack");

            var window = openWindow(app);
            compare(loadingCard(), null);
            tryVerify(function() { return !!window.userData; }, 1000);
            wait(500);
            compare(window.userData.windowState, WindowState.Carded);
        }

        // ---- the user goes elsewhere: minimized ----
        //
        // LunaSysMgr minimized an application that was loading on a press on
        // the card view (PreparingState and LoadingState::mousePressEvent),
        // the gesture area's tap and swipe up (SystemUiController::
        // handleKeyEvent) and the launcher (slotLauncherShown): its card
        // stayed in the stack, and its window came up there as a card.

        function checkMinimized(card, what) {
            verify(controller().minimized, what + ": not minimized");
            compare(loadingCard(), card, what);
            verify(groups().find(card), what + ": the card left the stack");
            verify(listView().listView.interactive, what + ": the card view still takes no presses");
        }

        function test_a_press_on_the_card_view_minimizes_it() {
            var card = launchAndWaitForCard(app);
            var area = findChild(cardView, "loadingPressArea");
            verify(area.enabled);
            mousePress(cardView, 20, cardView.height / 2);
            mouseRelease(cardView, 20, cardView.height / 2);
            checkMinimized(card, "press");
            verify(!area.enabled, "presses are still taken");
        }

        function test_going_elsewhere_minimizes_it() {
            var leave = [
                function() { windowManager.switchToLauncherView(); },
                function() { gestureStub.tapGesture(); },
                function() { gestureStub.swipeUpGesture(0); }
            ];
            for (var i = 0; i < leave.length; i++) {
                windowManager.switchToCardView();
                var card = launchAndWaitForCard(app);
                leave[i]();
                checkMinimized(card, "way out " + i);
                controller().cancel();
            }
        }

        // Its window comes up as a card where the loading card was, with the
        // splash fading over it, and nothing is opened.
        function test_minimized_window_comes_up_as_a_card() {
            var card = launchAndWaitForCard(app);
            tryCompare(card.userData, "loadingOffset", 0, 2000);
            var slot = groups().find(card);
            controller().minimize();

            var window = openWindow(app);
            compare(loadingCard(), null);
            verify(!controller().minimized);
            var pos = groups().find(window);
            compare(pos.group, slot.group);
            tryVerify(function() { return !!window.userData; }, 1000);
            tryVerify(function() { return !!findChild(window.userData, "loadingCardContent"); }, 1000);
            wait(300);
            compare(cardView.state, "cardList");
            compare(window.userData.windowState, WindowState.Carded);
            tryVerify(function() { return !findChild(window.userData, "loadingCardContent"); }, 2000);

            // The next new card is brought forward as ever.
            var other = openWindow("org.test.other");
            tryCompare(cardView, "state", "maximizedCard");
            compare(cardView.currentActiveWindow(), other);
        }

        // Opened again from the stack, it waits as before, and its window is
        // opened when it comes.
        function test_minimized_card_opened_again_opens_its_window() {
            var card = launchAndWaitForCard(app);
            controller().minimize();
            cardView.setCurrentCardState(WindowState.Maximized);
            verify(!controller().minimized);
            compare(cardView.state, "cardList");

            var window = openWindow(app);
            tryCompare(cardView, "state", "maximizedCard");
            compare(cardView.currentActiveWindow(), window);
        }

        // ---- the Home key (CardView.leaveApplication) ----

        // Home between the launch and SAM's "splash": there is no card to
        // minimize yet, so the launch is remembered as minimized, and the
        // card and the window after it stay in the stack.
        function test_home_before_the_splash_keeps_it_carded() {
            cardView.expectLaunch(app);
            cardView.leaveApplication();
            compare(cardView.loadingAppId, "");
            lifeEvent(app, "splash");
            lifeEvent(app, "launch");
            verify(controller().minimized, "the launch began unminimized");
            tryVerify(function() { return loadingCard() !== null; }, 1000);
            checkMinimized(loadingCard(), "home before the splash");
            verify(!findChild(cardView, "loadingPressArea").enabled);

            var window = openWindow(app);
            tryVerify(function() { return !!window.userData; }, 1000);
            wait(300);
            compare(cardView.state, "cardList");
            compare(window.userData.windowState, WindowState.Carded);
        }

        // Only the launches made before the key: the next one opens.
        function test_a_launch_after_home_opens_as_ever() {
            cardView.expectLaunch(app);
            cardView.leaveApplication();
            launch(app);
            verify(!controller().minimized);
            var window = openWindow(app);
            tryCompare(cardView, "state", "maximizedCard");
            compare(cardView.currentActiveWindow(), window);
        }

        // Home after the splash but before the card is in the stack, and a
        // window that is there before the card: no card takes it over, and
        // it still stays in the stack.
        function test_home_then_a_quick_window_keeps_it_carded() {
            launch(app);
            cardView.leaveApplication();
            verify(controller().minimized);
            compare(loadingCard(), null);
            var window = openWindow(app);
            compare(cardView.loadingAppId, "");
            tryVerify(function() { return !!window.userData; }, 1000);
            wait(300);
            compare(cardView.state, "cardList");
            compare(window.userData.windowState, WindowState.Carded);

            // The next new card is brought forward as ever.
            var other = openWindow("org.test.other");
            tryCompare(cardView, "state", "maximizedCard");
            compare(cardView.currentActiveWindow(), other);
        }

        // A finger on a capacitive Home key is seen by the gesture area too:
        // its tap, right after the key, does not open the card again.
        function test_a_tap_right_after_home_is_the_same_press() {
            var window = openCard(app);
            cardView.leaveApplication();
            windowManager.switchToCardView();
            compare(cardView.state, "cardList");
            gestureStub.tapGesture();
            wait(100);
            compare(cardView.state, "cardList");
            compare(window.userData.windowState, WindowState.Carded);

            // a tap of its own, later, opens it
            cardView.leftApplicationAt = Date.now() - cardView.keyThenTapWindowMs;
            gestureStub.tapGesture();
            tryCompare(cardView, "state", "maximizedCard");
        }

        // The launcher closing on a launch is the card view, and must not.
        function test_card_view_keeps_it() {
            launch(app);
            windowManager.switchToCardView();
            tryVerify(function() { return loadingCard() !== null; }, 1000);
        }

        // The group before it is in the middle again.
        function test_removal_goes_back_to_the_card_before() {
            var a = openCard("org.test.a");
            launchAndWaitForCard(app);
            controller().cancel();
            compare(cardView.currentActiveWindow(), a);
            verify(listView().listView.interactive);
        }

        // Not the group that came after it.
        function test_removal_does_not_go_to_the_card_after() {
            var a = openCard("org.test.a");
            openCard("org.test.b");
            cardView.setCurrentCard(a);
            launchAndWaitForCard(app);
            controller().cancel();
            compare(cardView.currentActiveWindow(), a);
        }

        // Leaving the maximized state while the loading card is the current
        // one tells it nothing: it is no client window.
        function test_card_view_state_changes_leave_it_alone() {
            var card = launchAndWaitForCard(app);
            cardView.state = "maximizedCard";
            cardView.state = "cardList";
            compare(card.state, "");
            compare(card.userData.windowState, WindowState.Carded);
        }

        function test_foreground_without_a_window_takes_it_away() {
            controller().foregroundGrace = 100;
            var card = launchAndWaitForCard(app);
            lifeEvent(app, "foreground");
            verify(loadingCard() !== null);
            tryVerify(function() { return loadingCard() === null; }, 1000);
            checkGone(card, "foreground");
        }

        function test_foreground_then_window_is_a_normal_handover() {
            controller().foregroundGrace = 300;
            launchAndWaitForCard(app);
            lifeEvent(app, "foreground");
            var window = openWindow(app);
            compare(loadingCard(), null);
            tryCompare(cardView, "state", "maximizedCard");
            compare(cardView.currentActiveWindow(), window);
        }

        function test_gives_up_on_an_application_that_shows_nothing() {
            controller().giveUpInterval = 500;
            var card = launchAndWaitForCard(app);
            tryVerify(function() { return loadingCard() === null; }, 2000);
            checkGone(card, "give up");
        }

        function test_events_for_other_applications_are_ignored() {
            launchAndWaitForCard(app);
            lifeEvent("org.test.other", "stop");
            lifeEvent("org.test.other", "background");
            compare(cardView.loadingAppId, app);
        }

        // ---- what is on it ----

        function test_icons_and_background() {
            var card = launchAndWaitForCard(app);
            tryVerify(function() { return card.appIcon.indexOf("default-app-icon.png") >= 0; }, 2000);
            compare(card.splashIcon, "");
            compare(card.splashBackground, "");

            controller().cancel();
            cardView.expectLaunch(app);
            sam.appLifeEventsChanged(app, "splash", "Test", false, false, "/usr/palm/applications/x/splash.png");
            tryVerify(function() { return loadingCard() !== null; }, 1000);
            compare(loadingCard().splashBackground, "/usr/palm/applications/x/splash.png");

            // SAM's stand-in for none: the application's folder.
            controller().cancel();
            cardView.expectLaunch(app);
            sam.appLifeEventsChanged(app, "splash", "Test", false, false, "file:///usr/palm/applications/x/");
            tryVerify(function() { return loadingCard() !== null; }, 1000);
            compare(loadingCard().splashBackground, "");
        }

        // Laid out at the window's size and scaled with the card, as
        // LunaSysMgr painted it on the window.
        function test_splash_is_scaled_with_the_card() {
            var card = launchAndWaitForCard(app);
            var content = findChild(card, "loadingCardContent");
            compare(content.width, cardView.defaultWindowWidth);
            compare(content.height, cardView.defaultWindowHeight);
            tryVerify(function() { return card.width > 0; });
            fuzzyCompare(content.scale, card.width / cardView.defaultWindowWidth, 0.001);
            verify(content.scale < 1);
        }

        // The glow: nothing for 900 ms after the card is made, then pulsing.
        function test_glow_pulses_900ms_after_the_card() {
            var card = launchAndWaitForCard(app);
            var glow = findChild(card, "splashGlow");
            wait(600);
            compare(glow.opacity, 0);
            tryVerify(function() { return glow.opacity > 0.5; }, 1500);
        }
    }
}
