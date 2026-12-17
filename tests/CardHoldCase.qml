import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0
import LunaNext.Common 0.1

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * How long a card has to be held before it lifts out of its group to be
 * dragged, for tst_CardHold (phone) and tst_CardHoldTablet.
 *
 * webOS 2.2.4 grabbed Qt 4.6.1's tap-and-hold, whose timer was 500 ms
 * (QTapAndHoldGestureRecognizer::recognize, startTimer(500)); LunaCE never set
 * it, so it had Qt 4.8's default, 700 ms (QTapAndHoldGesturePrivate::Timeout).
 * A MouseArea's own default is 800 ms.
 *
 * The card view is made in initTestCase, after the profile is set, because
 * Settings.tabletUi is read once.
 */
TestCase {
    id: testCase
    width: 480
    height: 800
    visible: true
    when: windowShown

    // "" for a phone, else a SettingsStub profile
    property string profile: ""
    // The hold time, in ms
    property int holdTime
    // How far a measured lift may be from it: the host's event loop is that
    // noisy (an 800 ms hold measured 769-849 ms), so the timing only shows
    // that the hold lifts the card; test_the_hold_time pins the value.
    readonly property int slack: 150
    readonly property int notBefore: holdTime - slack
    readonly property int by: holdTime + slack

    Compositor { id: compositor }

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

    Component {
        id: cardViewComponent
        CardView {
            width: 480
            height: 800
            compositorInstance: compositor
            gestureAreaInstance: gestureArea
            windowManagerInstance: windowManager
        }
    }

    property Item cardView
    property Item list

    function initTestCase() {
        if (profile !== "")
            verify(Settings.setProfile(profile));
        cardView = cardViewComponent.createObject(testCase);
        list = findChild(cardView, "cardGroupListView");
        verify(list);
    }

    function cleanup() {
        mouseRelease(cardView);
        list.cancelCardDrag();
        while (compositor.surfaceModel.count > 0)
            compositor.closeWindow(compositor.surfaceModel.get(0).obj);
        windowManager.switchToCardView();
    }

    function openCard(appId) {
        compositor.createFakeWindow("DummyWindow", { id: appId });
        var window = compositor.surfaceModel.get(compositor.surfaceModel.count - 1).obj;
        tryVerify(function() { return cardView.currentActiveWindow() === window; }, 1000, appId + " did not come forward");
        tryCompare(cardView, "state", "maximizedCard");
        // opened itself, not only current while the one before is open
        tryVerify(function() { return window.userData && window.userData.windowState === WindowState.Maximized; },
                  1000, appId + " did not open");
        return window;
    }

    // Two cards in the card view, settled, the press on the middle one.
    function cardsShown() {
        openCard("a");
        var b = openCard("b");
        cardView.setCurrentCardState(WindowState.Carded);
        compare(cardView.state, "cardList");
        tryCompare(b.userData, "width", list.cardWindowWidth);
        wait(400);
        waitForRendering(cardView);
        return b.userData.mapToItem(cardView, b.userData.width / 2, b.userData.height / 2);
    }

    function test_a_held_card_lifts_after_the_hold_time() {
        var p = cardsShown();
        compare(list.draggedWindow, null);
        mousePress(cardView, p.x, p.y);
        var t0 = Date.now(), lifted = -1;
        // When it lifts, measured, not waited for: a wait can overshoot.
        while (Date.now() - t0 < 2000) {
            if (list.draggedWindow !== null) { lifted = Date.now() - t0; break; }
            wait(5);
        }
        verify(lifted >= 0, "never lifted");
        verify(lifted > notBefore, "lifted after " + lifted + " ms, before " + notBefore);
        verify(lifted < by, "lifted after " + lifted + " ms, not by " + by);
        mouseRelease(cardView, p.x, p.y);
        tryCompare(list, "draggedWindow", null);
    }

    function test_the_hold_time() {
        var p = cardsShown();
        var area = findChild(cardView, "cardHoldArea");
        verify(area);
        compare(area.pressAndHoldInterval, holdTime);
    }

    function test_a_press_let_go_early_lifts_nothing() {
        var p = cardsShown();
        mousePress(cardView, p.x, p.y);
        wait(notBefore);
        mouseRelease(cardView, p.x, p.y);
        wait(by - notBefore + 300);
        compare(list.draggedWindow, null);
    }
}
