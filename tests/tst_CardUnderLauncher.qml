import QtQuick 2.15 // Connections.enabled
import QtTest 1.0
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * The launcher opened over an open card (its key, Just Type) leaves the card
 * open behind it, without the keyboard, and closing the launcher opens the card
 * again, as LunaSysMgr did (OverlayWindowManager::slotLauncherOpened and
 * slotLauncherClosed, focusMaximizedCardWindow), in webOS 2.2.4 and LunaCE.
 * It went back to the card view. Opened from the card view, the launcher
 * still closes to the card view.
 *
 * The window manager is a stub with the signals the launcher sends: opening
 * is switchToLauncherView, closing switchToCardView.
 */
TestCase {
    id: testCase
    name: "CardUnderLauncher"
    width: 480
    height: 800
    visible: true
    when: windowShown

    Compositor {
        id: compositor
        property var keys: []
        property QtObject defaultSeat: QtObject {
            function sendKeyEvent(key, pressed) { compositor.keys.push([key, pressed]); }
        }
    }

    Item {
        id: windowManager
        property int nbRegisteredTapActionsBeforeTap: 0
        signal switchToMaximize(Item window)
        signal switchToFullscreen(Item window)
        signal switchToCardView()
        signal switchToLauncherView()
        signal backAction(int modifiers)
        signal switchToLockscreen()
        signal switchToDockMode()
        function isScreenLocked() { return false; }
    }

    Item {
        id: gestureArea
        signal tapGesture()
        signal swipeUpGesture(int modifiers)
        signal swipeLeftGesture(int modifiers)
        signal swipeDownGesture(int modifiers)
    }

    // The launcher closes on back; heard before and after the card view.
    property bool launcherUp: false
    function closeLauncherOnBack() {
        if (launcherUp) {
            launcherUp = false;
            windowManager.switchToCardView();
        }
    }
    Connections {
        enabled: testCase.launcherHearsFirst
        target: windowManager
        function onBackAction(modifiers) { testCase.closeLauncherOnBack(); }
    }
    property bool launcherHearsFirst: true

    CardView {
        id: cardView
        width: 480
        height: 800
        compositorInstance: compositor
        gestureAreaInstance: gestureArea
        windowManagerInstance: windowManager
    }

    Connections {
        enabled: !testCase.launcherHearsFirst
        target: windowManager
        function onBackAction(modifiers) { testCase.closeLauncherOnBack(); }
    }

    SignalSpy { id: maximizeSpy; target: windowManager; signalName: "switchToMaximize" }
    SignalSpy { id: fullscreenSpy; target: windowManager; signalName: "switchToFullscreen" }

    function init() {
        failOnWarning(/TypeError|ReferenceError|Unable to assign/);
    }

    function cleanup() {
        while (compositor.surfaceModel.count > 0)
            compositor.closeWindow(compositor.surfaceModel.get(0).obj);
        windowManager.switchToCardView();
        wait(50);
        maximizeSpy.clear();
        fullscreenSpy.clear();
    }

    function openCard(appId) {
        compositor.createFakeWindow("DummyWindow", { id: appId });
        var window = compositor.surfaceModel.get(compositor.surfaceModel.count - 1).obj;
        tryVerify(function() { return cardView.currentActiveWindow() === window; }, 1000, appId + " did not come forward");
        tryCompare(cardView, "state", "maximizedCard");
        tryCompare(window.userData, "windowState", WindowState.Maximized);
        maximizeSpy.clear();
        fullscreenSpy.clear();
        return window;
    }

    function test_a_maximized_card_stays_open_under_the_launcher() {
        var window = openCard("a");
        verify(window.userData.focus, "the open card has no focus to begin with");
        windowManager.switchToLauncherView();
        wait(100);
        compare(cardView.state, "maximizedCard");
        compare(window.userData.windowState, WindowState.Maximized);
        compare(cardView.behindLauncher, window);
        verify(!window.userData.focus, "the card under the launcher kept the keyboard");
    }

    function test_closing_the_launcher_opens_the_card_again() {
        var window = openCard("a");
        windowManager.switchToLauncherView();
        wait(50);
        windowManager.switchToCardView();
        tryCompare(maximizeSpy, "count", 1);
        compare(maximizeSpy.signalArguments[0][0], window);
        compare(cardView.state, "maximizedCard");
        compare(window.userData.windowState, WindowState.Maximized);
        verify(window.userData.focus, "the card did not get the keyboard back");
        compare(cardView.behindLauncher, null);
        // and it stays open
        wait(300);
        compare(cardView.state, "maximizedCard");
        compare(maximizeSpy.count, 1);
    }

    function test_back_closes_the_launcher_and_spares_the_card_data() {
        return [ { tag: "launcher hears first", first: true },
                 { tag: "card view hears first", first: false } ];
    }
    function test_back_closes_the_launcher_and_spares_the_card(data) {
        launcherHearsFirst = data.first;
        openCard("a");
        compositor.keys = [];
        windowManager.backAction(0);
        compare(compositor.keys, [[Qt.Key_Escape, true], [Qt.Key_Escape, false]], "the open card got no back");

        compositor.keys = [];
        windowManager.switchToLauncherView();
        launcherUp = true;
        windowManager.backAction(0);
        verify(!launcherUp);
        compare(compositor.keys, [], "the card under the launcher got the back too");

        tryCompare(maximizeSpy, "count", 1);
        windowManager.backAction(0);
        compare(compositor.keys.length, 2, "the next back did not reach the card");
    }

    function test_a_fullscreen_card_opens_fullscreen_again() {
        var window = openCard("a");
        verify(cardView.setFullScreenMode(window, true));
        tryCompare(cardView, "state", "fullscreenCard");
        fullscreenSpy.clear();
        windowManager.switchToLauncherView();
        wait(50);
        compare(cardView.state, "fullscreenCard");
        windowManager.switchToCardView();
        tryCompare(fullscreenSpy, "count", 1);
        compare(cardView.state, "fullscreenCard");
        compare(window.userData.windowState, WindowState.Fullscreen);
        compare(maximizeSpy.count, 0);
    }

    function test_opened_from_the_card_view_it_closes_to_the_card_view() {
        var window = openCard("a");
        cardView.setCurrentCardState(WindowState.Carded);
        compare(cardView.state, "cardList");
        windowManager.switchToLauncherView();
        compare(cardView.behindLauncher, null);
        windowManager.switchToCardView();
        wait(300);
        compare(cardView.state, "cardList");
        compare(window.userData.windowState, WindowState.Carded);
        compare(maximizeSpy.count, 0);
    }

    // Another card asked for, or this one put in the stack, while the launcher
    // is up: that wins, and nothing reopens the old card afterwards.
    function test_a_card_change_under_the_launcher_wins() {
        var window = openCard("a");
        windowManager.switchToLauncherView();
        wait(50);
        cardView.setCurrentCardState(WindowState.Carded);
        compare(cardView.behindLauncher, null);
        compare(cardView.state, "cardList");
        wait(300);
        compare(cardView.state, "cardList");
        compare(window.userData.windowState, WindowState.Carded);
        compare(maximizeSpy.count, 0);
    }

    function test_a_card_closed_under_the_launcher_is_not_reopened() {
        var a = openCard("a");
        var b = openCard("b");
        windowManager.switchToLauncherView();
        wait(50);
        compositor.closeWindow(b);
        tryVerify(function() { return cardView.behindLauncher !== b; });
        windowManager.switchToCardView();
        wait(300);
        compare(maximizeSpy.count, 0);
        compare(cardView.state, "cardList");
        compare(a.userData.windowState, WindowState.Carded);
    }

    // opened again: the launcher over it once more
    function test_the_launcher_opened_twice() {
        var window = openCard("a");
        for (var i = 0; i < 2; ++i) {
            windowManager.switchToLauncherView();
            wait(50);
            verify(!window.userData.focus);
            windowManager.switchToCardView();
            tryCompare(maximizeSpy, "count", i + 1);
            verify(window.userData.focus);
        }
        compare(cardView.state, "maximizedCard");
    }
}
