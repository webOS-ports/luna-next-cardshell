import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * Only the card in the middle of the stack is ever open. Opening a card and
 * going back to the card view act on that card alone, so anything that moved
 * the middle without putting the open card back left it open beside it,
 * drawn at full size and reaching down behind the launch bar:
 *
 * - a loading card given up (its application never showed a window) after
 *   another card was opened made the group left of it the middle one, with
 *   the open card on its right;
 * - an application launched from the launcher, opened over an open card,
 *   put its loading card in the middle while the card under the launcher
 *   stayed open, and the card view thought it was still showing it.
 *
 * Each case checks that the only open card is the middle one, and that
 * every card in the stack is drawn at card size.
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
        signal swipeDownGesture(int modifiers)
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
        name: "OneOpenCard"
        when: windowShown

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

        function lifeEvent(appId, event) {
            sam.appLifeEventsChanged(appId, event, "Test", false, false, "");
        }
        function launch(appId) {
            cardView.expectLaunch(appId);
            lifeEvent(appId, "splash");
            lifeEvent(appId, "launch");
        }
        function openWindow(appId) {
            compositor.createFakeWindow("DummyWindow", { id: appId });
            return compositor.surfaceModel.get(compositor.surfaceModel.count - 1).obj;
        }
        function openCard(appId) {
            var w = openWindow(appId);
            tryVerify(function() { return cardView.currentActiveWindow() === w; }, 2000);
            tryCompare(cardView, "state", "maximizedCard");
            wait(400);
            return w;
        }

        function dump(label) {
            var s = label + ": state=" + cardView.state + " cur=" + (cardView.currentActiveWindow() ? cardView.currentActiveWindow().appId : null)
                    + " idx=" + listView().listView.currentIndex + " |";
            for (var g = 0; g < groups().count; g++) {
                var wl = groups().get(g).windowList;
                s += " [";
                for (var c = 0; c < wl.count; c++) {
                    var w = wl.get(c).window;
                    var u = w ? w.userData : null;
                    var d = u && u.parent ? u.parent.parent : null;
                    s += (w ? w.appId : "?") + ":" + (u ? u.windowState : "-") + "/h" + (d ? Math.round(d.height) : "-") + " ";
                }
                s += "]";
            }
            console.warn(s);
        }

        // Only the current card may be open, and every carded card is drawn card-sized
        function check(label) {
            wait(500);
            var cur = cardView.currentActiveWindow();
            var cardH = listView().cardWindowHeight;
            var bad = [];
            for (var i = 0; i < compositor.surfaceModel.count; i++) {
                var w = compositor.surfaceModel.get(i).obj;
                var u = w.userData;
                if (!u) continue;
                if (u.windowState !== WindowState.Carded && w !== cur)
                    bad.push(w.appId + " is open but not current");
                var d = u.parent ? u.parent.parent : null;
                if (d && d.hasOwnProperty("cardHeight") && u.windowState === WindowState.Carded && Math.abs(d.height - cardH) > 1)
                    bad.push(w.appId + " carded but drawn " + d.height + " (card " + cardH + ")");
                if (d && d.hasOwnProperty("cardHeight") && u.windowState !== WindowState.Carded && Math.abs(d.height - cardH) < 1)
                    bad.push(w.appId + " open but drawn card-sized");
            }
            if (cardView.state === "cardList" && cur && cur.userData && cur.userData.windowState !== WindowState.Carded)
                bad.push("card list but current open");
            if (cardView.state === "maximizedCard" && (!cur || !cur.userData || cur.userData.windowState !== WindowState.Maximized))
                bad.push("maximizedCard state but current not maximized");
            if (bad.length > 0)
                dump(label);
            verify(bad.length === 0, label + ": " + bad.join("; "));
        }

        function init() {
            var c = controller();
            c.expectInterval = 10000;
            c.giveUpInterval = 20000;
        }

        function cleanup() {
            controller().cancel();
            controller().__expected = [];
            while (compositor.surfaceModel.count > 0)
                compositor.closeWindow(compositor.surfaceModel.get(0).obj);
            windowManager.switchToCardView();
            tryCompare(groups(), "count", 0);
            wait(100);
        }

        function test_launch_under_the_launcher() {
            openCard("a"); var b = openCard("b");
            windowManager.switchToLauncherView();
            launch("c");
            wait(300); // loading card in
            windowManager.switchToCardView();
            check("after launcher closed");
            openWindow("c");
            wait(1500);
            check("after window");
        }

        function test_window_comes_under_the_launcher() {
            openCard("a"); openCard("b");
            windowManager.switchToLauncherView();
            launch("c");
            wait(300);
            openWindow("c");
            wait(1500);
            check("window under launcher");
            windowManager.switchToCardView();
            check("launcher closed");
        }

        function test_launcher_closed_before_the_loading_card() {
            openCard("a"); openCard("b");
            windowManager.switchToLauncherView();
            launch("c");
            windowManager.switchToCardView();
            wait(50);
            check("closed at once");
            openWindow("c");
            wait(1500);
            check("window");
        }

        function test_card_on_the_left_closes() {
            var a = openCard("a"); openCard("b"); openCard("c");
            cardView.focusApplication("b");
            check("b open");
            compositor.closeWindow(a);
            check("a closed");
        }

        function test_card_on_the_right_closes() {
            openCard("a"); openCard("b"); var c = openCard("c");
            cardView.focusApplication("b");
            check("b open");
            compositor.closeWindow(c);
            check("c closed");
        }

        function test_loading_card_given_up_after_opening_a_card_on_the_left() {
            openCard("a"); openCard("b");
            launch("c");
            wait(300);
            cardView.focusApplication("a");
            check("a focused while loading");
            controller().cancel();
            check("cancelled");
        }

        function test_launch_from_an_open_card() {
            openCard("a"); openCard("b"); openCard("c");
            cardView.focusApplication("b");
            launch("d");
            wait(300);
            check("loading");
            openWindow("d");
            wait(1500);
            check("d");
        }

        function test_window_without_a_loading_card() {
            openCard("a"); openCard("b"); openCard("c");
            cardView.focusApplication("a");
            openWindow("d"); // a service opened a card on its own
            wait(1500);
            check("d");
            cardView.setCurrentCardState(WindowState.Carded);
            check("carded");
        }

        function test_window_comes_while_locked() {
            openCard("a"); openCard("b"); openCard("c");
            cardView.focusApplication("b");
            windowManager.switchToLockscreen();
            launch("d");
            wait(300);
            openWindow("d");
            wait(1500);
            windowManager.switchToMaximize(null);
            check("unlock");
        }

        function test_quick_open_and_close() {
            openCard("a"); var b = openCard("b"); var c = openCard("c");
            cardView.setCurrentCardState(WindowState.Carded);
            wait(400);
            for (var i = 0; i < 6; i++) {
                cardView.setCurrentCard(i % 2 ? b : c);
                cardView.setCurrentCardState(WindowState.Maximized);
                wait(30 + 20 * i);
                cardView.setCurrentCardState(WindowState.Carded);
                wait(20);
            }
            check("carded");
        }

        function test_launch_under_the_launcher_between_groups() {
            openCard("a"); openCard("b"); openCard("c");
            cardView.focusApplication("b");
            wait(400);
            windowManager.switchToLauncherView();
            launch("d");
            wait(300);
            windowManager.switchToCardView();
            check("launcher closed");
            openWindow("d");
            wait(1500);
            check("d");
            cardView.setCurrentCardState(WindowState.Carded);
            check("carded");
        }

        function test_loading_card_given_up_after_opening_a_card_on_the_right() {
            openCard("a"); openCard("b"); openCard("c");
            cardView.focusApplication("b");
            wait(400);
            cardView.setCurrentCardState(WindowState.Carded);
            launch("d");               // loading card between b and c
            wait(300);
            controller().minimize();   // user taps the card view
            cardView.focusApplication("c"); // and opens c, right of it
            check("c open");
            controller().cancel();     // d never shows a window (give-up)
            check("given up");
        }

        function test_launch_of_a_running_app_from_an_open_card() {
            openCard("a"); openCard("b"); openCard("c");
            cardView.focusApplication("a");
            launch("c"); // already running: comes forward
            wait(1500);
            check("running app");
        }
    }
}
