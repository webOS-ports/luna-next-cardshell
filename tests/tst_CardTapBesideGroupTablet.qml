import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0
import LunaNext.Common 0.1

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * A tablet: a tap on empty space beside the middle group does nothing, as on
 * LunaCE (CardWindowManager::handleTapGestureMinimized, mini-cards off). A
 * phone's moves one group that way, as webOS 2.2.4 did (tst_CardTapSideGroup).
 * Held there for the 700 ms a card is held, or held on a card of a side
 * group, it moves one group that way on a tablet too, as on LunaCE and 2.2.4
 * (handleTapAndHoldGestureMinimized), and lifts no card.
 *
 * Its own file because the profile is process-wide (see run-tests.sh); the card
 * view is made after it is set, as Settings.tabletUi is read once.
 */
TestCase {
    id: testCase
    name: "CardTapBesideGroupTablet"
    width: 480
    height: 800
    visible: true
    when: windowShown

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
        verify(Settings.setProfile("tp"));
        verify(Settings.tabletUi);
        cardView = cardViewComponent.createObject(testCase);
        list = findChild(cardView, "cardGroupListView");
        verify(list);
    }

    function cleanup() {
        mouseRelease(cardView);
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

    function test_a_tap_beside_the_middle_group_does_nothing() {
        var windows = [openCard("a"), openCard("b"), openCard("c")];
        cardView.setCurrentCardState(WindowState.Carded);
        compare(cardView.state, "cardList");
        list.listView.currentIndex = 1;
        for (var i = 0; i < windows.length; ++i)
            tryCompare(windows[i].userData, "width", list.cardWindowWidth);
        wait(500);
        // empty space above the cards, either side of the middle column,
        // each looked at on its own: a step back would hide a step there
        mouseClick(cardView, 30, 80);
        wait(500);
        compare(list.listView.currentIndex, 1, "a tap on the left moved the strip");
        mouseClick(cardView, cardView.width - 30, 80);
        wait(500);
        compare(list.listView.currentIndex, 1, "a tap on the right moved the strip");
        compare(cardView.state, "cardList");
    }

    function openThree() {
        var windows = [openCard("a"), openCard("b"), openCard("c")];
        cardView.setCurrentCardState(WindowState.Carded);
        compare(cardView.state, "cardList");
        for (var i = 0; i < windows.length; ++i)
            tryCompare(windows[i].userData, "width", list.cardWindowWidth);
        return windows;
    }

    function holdUntilMoved(p, from, upTo) {
        mousePress(cardView, p.x, p.y);
        var t0 = Date.now();
        while (Date.now() - t0 < upTo) {
            if (list.listView.currentIndex !== from)
                return Date.now() - t0;
            wait(5);
        }
        return -1;
    }

    function test_the_hold_time_beside_the_group() {
        compare(findChild(list, "besideGroupTap").longPressThreshold, 0.7);
    }

    function test_a_hold_beside_the_middle_group_moves_one_group_that_way() {
        openThree();
        list.listView.currentIndex = 1;
        wait(500);
        var after = holdUntilMoved(Qt.point(30, 80), 1, 1500);
        verify(after >= 550 && after <= 850, "moved after " + after + " ms");
        compare(list.listView.currentIndex, 0);
        mouseRelease(cardView, 30, 80);
        wait(500);
        compare(list.listView.currentIndex, 0);
        after = holdUntilMoved(Qt.point(cardView.width - 30, 80), 0, 1500);
        verify(after >= 550 && after <= 850, "moved after " + after + " ms");
        mouseRelease(cardView, cardView.width - 30, 80);
        wait(500);
        compare(list.listView.currentIndex, 1);
        compare(cardView.state, "cardList");
    }

    function test_a_card_held_in_a_side_group_moves_one_group_and_is_not_lifted() {
        var w = openThree();
        compare(list.listView.currentIndex, 2);
        wait(500);
        var item = list.listView.itemAtIndex(1);
        var p = item.mapToItem(cardView, list.cardWindowWidth - 15, item.height / 2);
        verify(p.x > 0 && p.x < cardView.width, "group b is off the screen at " + p.x);
        verify(holdUntilMoved(p, 2, 1500) >= 0, "a hold on a side card did not move the strip");
        compare(list.listView.currentIndex, 1);
        compare(list.draggedWindow, null);
        verify(!w[1].userData.Drag.active, "b was lifted");
        mouseRelease(cardView, p.x, p.y);
        wait(500);
        compare(list.listView.currentIndex, 1);
        tryVerify(function() { return w[1].userData.parent && w[1].userData.parent.objectName === "cardSlot"; });
    }
}
