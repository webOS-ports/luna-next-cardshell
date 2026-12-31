import QtQuick 2.15
import QtTest 1.0
import LunaNext.Common 0.1
import WebOSCoreCompositor 1.0

import "../qml"
import "../qml/WindowStateStub.js" as WindowState

/*
 * The Home key's action, "shell.home" (CardsArea.goHome()), in the whole
 * shell: CardShell is loaded as mainDesktop.qml loads it, against
 * luneos-components' mocks. It takes an open application back to its card
 * and closes the launcher - and only where the shell's own gestures work.
 * In dock mode it brought the status bar and the launch bar back over the
 * clock, and in First Use, which has no gesture area for that very reason,
 * it carded the First Use application.
 *
 * The lock screen and dock mode are put up by hand, as com.palm.display's
 * lockStatus puts them up: the LunaService mock can only unlock.
 */
Item {
    id: root
    width: 480
    height: 800

    Compositor {
        id: compositor
        property QtObject globalCompositor: compositor
    }

    OrientationHelper {
        id: orientationHelper
        automaticOrientation: false
        transitionEnabled: false

        Loader {
            id: shellLoader
            property QtObject compositor: compositor
            property string cardShellState: "normal"
            anchors.fill: parent
            focus: true
            source: "../qml/CardShell.qml"
        }
    }

    TestCase {
        id: testCase
        name: "HomeKey"
        when: windowShown

        property Item cardsArea: null
        property Item cardView: null
        property Item launcher: null
        property Item statusBar: null
        property Item lockScreen: null
        property Item dockMode: null
        property Item gestureArea: null

        // The first item under item that has all of these properties.
        function having(item, names, depth) {
            if (!item || depth > 40)
                return null;
            var all = true;
            for (var n = 0; n < names.length && all; n++)
                all = item[names[n]] !== undefined;
            if (all)
                return item;
            var children = item.children || [];
            for (var i = 0; i < children.length; i++) {
                var found = having(children[i], names, depth + 1);
                if (found)
                    return found;
            }
            return null;
        }

        function initTestCase() {
            compare(shellLoader.status, Loader.Ready);
            cardsArea = having(shellLoader.item, ["goHome", "gesturesEnabled"], 0);
            verify(cardsArea, "no CardsArea");
            cardView = having(cardsArea, ["behindLauncher", "leaveApplication"], 0);
            launcher = having(cardsArea, ["lastHardwareKeyToggleAt", "launcherActive"], 0);
            statusBar = having(cardsArea, ["hideSystemMenu", "dockModeAppMenuTitle", "blackMode"], 0);
            lockScreen = having(cardsArea, ["padUnlock", "locked", "isFirstUse"], 0);
            dockMode = having(cardsArea, ["dockModeActive"], 0);
            gestureArea = cardsArea.gestureAreaInstance;
            verify(cardView && launcher && statusBar && lockScreen && dockMode && gestureArea);
        }

        // What LockScreen's handleLockStatus does for "locked" and "unlocked"
        function setLock(status) {
            lockScreen.state = (status === "lock") ? "pad" : "none";
        }

        function init() {
            shellLoader.cardShellState = "normal";
            dockMode.dockModeActive = false;
            // as DockMode's handleLockStatus does on leaving: its tap action
            // would take the next tap on the gesture area
            cardsArea.removeTapAction("deactivateDockMode");
            if (lockScreen.locked)
                setLock("unlock");
            tryCompare(lockScreen, "locked", false);
            cardsArea.switchToCardView();
            tryCompare(cardsArea, "gesturesEnabled", true);
            cardView.leftApplicationAt = 0;
            launcher.lastHardwareKeyToggleAt = 0;
        }

        function cleanup() {
            while (compositor.surfaceModel.count > 0)
                compositor.closeWindow(compositor.surfaceModel.get(0).obj);
            wait(50);
        }

        function openCard(appId) {
            compositor.createFakeWindow("DummyWindow", { id: appId });
            var window = compositor.surfaceModel.get(compositor.surfaceModel.count - 1).obj;
            tryVerify(function() { return cardView.currentActiveWindow() === window; }, 2000, appId + " did not come forward");
            tryCompare(cardView, "state", "maximizedCard");
            tryCompare(window.userData, "windowState", WindowState.Maximized);
            tryCompare(launcher, "state", "hidden");
            return window;
        }

        function test_home_cards_the_open_application() {
            var window = openCard("org.test.a");
            cardsArea.goHome();
            tryCompare(cardView, "state", "cardList");
            compare(window.userData.windowState, WindowState.Carded);
            compare(launcher.state, "launchbar");
        }

        function test_home_closes_the_launcher_over_an_application() {
            var window = openCard("org.test.a");
            cardsArea.toggleLauncher();
            tryCompare(launcher, "state", "fullLauncher");
            compare(cardView.behindLauncher, window);
            cardsArea.goHome();
            tryCompare(launcher, "state", "launchbar");
            wait(300);
            compare(cardView.state, "cardList");
            compare(window.userData.windowState, WindowState.Carded);
        }

        // The finger on a capacitive Home key, seen by the gesture area as a
        // tap right after: the card the key put in the stack stays there.
        function test_the_tap_of_the_same_press_does_not_reopen_it() {
            var window = openCard("org.test.a");
            cardsArea.goHome();
            tryCompare(cardView, "state", "cardList");
            gestureArea.tapGesture();
            wait(100);
            compare(cardView.state, "cardList");
            compare(window.userData.windowState, WindowState.Carded);

            // a tap of its own, later, opens it
            cardView.leftApplicationAt = Date.now() - cardView.keyThenTapWindowMs;
            gestureArea.tapGesture();
            tryCompare(cardView, "state", "maximizedCard");
        }

        function test_home_does_nothing_in_dock_mode() {
            dockMode.dockModeActive = true;
            tryCompare(statusBar, "state", "dockmode");
            verify(!cardsArea.gesturesEnabled);
            verify(!cardView.visible);
            var launcherState = launcher.state;

            cardsArea.goHome();
            wait(100);
            compare(statusBar.state, "dockmode", "the status bar left dock mode");
            verify(!cardView.visible, "the card view came up under the dock");
            compare(launcher.state, launcherState);
            compare(lockScreen._stateBeforeLock, "dockmode", "the next unlock would go to the card view");
        }

        function test_home_does_not_leave_first_use() {
            shellLoader.cardShellState = "firstuse";
            tryCompare(cardsArea, "state", "firstuse");
            verify(!cardsArea.gesturesEnabled);
            var window = openCard("org.webosports.app.firstuse");

            cardsArea.goHome();
            wait(300);
            compare(cardView.state, "maximizedCard", "the First Use application was carded");
            compare(window.userData.windowState, WindowState.Maximized);
            compare(launcher.state, "hidden");
        }

        function test_home_does_nothing_on_the_lock_screen() {
            var window = openCard("org.test.a");
            setLock("lock");
            tryCompare(lockScreen, "locked", true);
            cardsArea.goHome();
            wait(100);
            compare(lockScreen._stateBeforeLock, "minimize");
            setLock("unlock");
            tryCompare(lockScreen, "locked", false);
            tryCompare(cardView, "state", "maximizedCard");
            compare(window.userData.windowState, WindowState.Maximized);
        }
    }
}
