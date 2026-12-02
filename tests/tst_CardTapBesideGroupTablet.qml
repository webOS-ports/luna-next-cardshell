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
}
