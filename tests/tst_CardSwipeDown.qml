import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowManager"
import "../qml/WindowStateStub.js" as WindowState

/*
 * A swipe down into the gesture area opens the card in the middle of the
 * card view again, as on LunaSysMgr, in webOS 2.2.4 and LunaCE
 * (Key_CoreNavi_SwipeDown in SystemUiController::handleKeyEvent). Nothing
 * listened for it.
 */
TestCase {
    id: testCase
    name: "CardSwipeDown"
    width: 480
    height: 800
    // A TestCase is hidden by default, and a hidden MouseArea gets no input.
    visible: true
    when: windowShown

    Compositor { id: compositor }

    // What CardView sees: the mock's windows, but a close only asked for.
    QtObject {
        id: slowCompositor
        property ListModel surfaceModel: compositor.surfaceModel
        property var closeRequests: []
        signal surfaceMapped(variant window)
        signal surfaceUnmapped(variant window)
        function closeWindow(window) { closeRequests.push(window); }
    }
    Connections {
        target: compositor
        function onSurfaceMapped(window) { slowCompositor.surfaceMapped(window); }
        function onSurfaceUnmapped(window) { slowCompositor.surfaceUnmapped(window); }
    }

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

    // At the bottom of the screen, under the card view, as in CardsArea.
    Item {
        id: gestureArea
        y: 760
        width: 480
        height: 40
        signal tapGesture()
        signal swipeUpGesture(int modifiers)
        signal swipeLeftGesture(int modifiers)
        signal swipeDownGesture(int modifiers)
    }

    CardView {
        id: cardView
        width: 480
        height: 760
        compositorInstance: slowCompositor
        gestureAreaInstance: gestureArea
        swipingDownIntoGestureArea: swipeDownIntoGestureArea.comingIn
        windowManagerInstance: windowManager
    }

    // As CardsArea has it: over everything.
    SwipeDownIntoGestureArea {
        id: swipeDownIntoGestureArea
        anchors.fill: parent
        gestureArea: gestureArea
        onSwipeDown: gestureArea.swipeDownGesture(0)
    }

    // The shape of the mock's FakeWindowBase, which its qmldir does not export.
    Component {
        id: earlyWindow
        Item {
            property string type: "_WEBOS_WINDOW_TYPE_CARD"
            property string appId
            property var windowProperties
            property var userData
            signal exposedChanged(bool exposed)
            function takeFocus() { focus = true; }
            function changeSize(size) { width = size.width; height = size.height; }
        }
    }

    readonly property Item list: findChild(cardView, "cardGroupListView")
    readonly property var groups: list ? list.cardGroupModel : null

    function init() {
        failOnWarning(/TypeError|ReferenceError|Unable to assign|Binding loop detected for property "cardSpread"/);
    }

    function cleanup() {
        slowCompositor.closeRequests = [];
        mouseRelease(cardView);
        list.cancelCardDrag();
        while (compositor.surfaceModel.count > 0)
            compositor.closeWindow(compositor.surfaceModel.get(0).obj);
        windowManager.switchToCardView();
        list.enableDragnDrop = true;
    }

    function openCard(appId) {
        compositor.createFakeWindow("DummyWindow", { id: appId });
        var window = compositor.surfaceModel.get(compositor.surfaceModel.count - 1).obj;
        // A new card is selected, and so opened, 10 ms after it is inserted.
        tryVerify(function() { return cardView.currentActiveWindow() === window; }, 1000, appId + " did not come forward");
        tryCompare(cardView, "state", "maximizedCard");
        return window;
    }

    //! Open cards in order and leave the card view showing, the last one current
    function openCards(appIds) {
        var windows = {};
        for (var i = 0; i < appIds.length; ++i)
            windows[appIds[i]] = openCard(appIds[i]);
        cardView.setCurrentCardState(WindowState.Carded);
        compare(cardView.state, "cardList");
        waitForCards();
        return windows;
    }

    // Every card carded and done shrinking into its slot
    function waitForCards() {
        for (var i = 0; i < compositor.surfaceModel.count; ++i) {
            var wrapper = compositor.surfaceModel.get(i).obj.userData;
            tryCompare(wrapper, "windowState", WindowState.Carded);
            tryCompare(wrapper, "width", list.cardWindowWidth);
        }
        // and done sliding into its place in the stack: a press on a card
        // that moves under it is not a press-and-hold.
        var last = "";
        tryVerify(function() {
            var now = [];
            for (var i = 0; i < compositor.surfaceModel.count; ++i) {
                var p = compositor.surfaceModel.get(i).obj.userData.mapToItem(cardView, 0, 0);
                now.push(Math.round(p.x) + "," + Math.round(p.y));
            }
            now = now.join(" ");
            var still = now === last;
            last = now;
            wait(50);
            return still;
        }, 5000, "the cards did not stop moving");
        waitForRendering(cardView);
    }

    // The groups as a string: "a b | c", the current card of each in [].
    function layout() {
        var out = [];
        for (var g = 0; g < groups.count; ++g) {
            var group = groups.get(g), cards = [];
            for (var c = 0; c < group.windowList.count; ++c) {
                var n = group.windowList.get(c).window.appId;
                cards.push(c === group.currentCardInGroup ? "[" + n + "]" : n);
            }
            out.push(cards.join(" "));
        }
        return out.join(" | ");
    }

    // Every card in one slot, the slot's shadow showing, nothing being dragged.
    function checkSettled() {
        compare(list.draggedWindow, null);
        verify(list.listView.interactive, "the list is still frozen");
        var inModel = 0;
        for (var g = 0; g < groups.count; ++g)
            inModel += groups.get(g).windowList.count;
        compare(inModel, compositor.surfaceModel.count, "cards in the groups vs windows");

        for (var i = 0; i < compositor.surfaceModel.count; ++i) {
            var window = compositor.surfaceModel.get(i).obj;
            var wrapper = window.userData;
            verify(wrapper, window.appId + " has no wrapper");
            verify(!wrapper.Drag.active, window.appId + " is still being dragged");
            tryVerify(function() { return wrapper.parent && wrapper.parent.objectName === "cardSlot"; },
                      1000, window.appId + " is not in a slot");
            // The slot's delegate is the one for this window, and shows its shadow.
            var delegate = wrapper.parent.parent;
            compare(delegate.windowUserData, wrapper);
            compare(delegate.anchorWindowUserData, true);
            compare(wrapper.x, 0);
            compare(wrapper.y, 0);
        }
    }

    // Centre of card `card` of group `group`, in cardView's coordinates.
    function cardCentre(group, card) {
        var item = list.listView.itemAtIndex(group);
        verify(item, "group " + group + " has no delegate");
        var cardWidth = list.cardWindowWidth;
        var x = item.cardSpread * cardWidth * card + cardWidth / 2;
        return item.mapToItem(cardView, x, item.height / 2);
    }

    function holdAt(p) {
        mousePress(cardView, p.x, p.y);
        // Past the MouseArea's press-and-hold interval
        wait(1000);
        verify(list.draggedWindow !== null, "press and hold did not start a drag");
    }

    function dragTo(from, to) {
        var steps = 12;
        for (var i = 1; i <= steps; ++i) {
            mouseMove(cardView, from.x + (to.x - from.x) * i / steps, from.y + (to.y - from.y) * i / steps);
            wait(20);
        }
        // Let the reorder step settle and the last position be taken.
        wait(500);
        mouseMove(cardView, to.x, to.y);
        wait(400);
    }


    function offCentre() {
        var group = list.listView.currentItem;
        verify(group, "no current group");
        return group.mapToItem(cardView, group.width / 2, 0).x - cardView.width / 2;
    }

    function test_a_swipe_down_opens_the_card_in_the_middle() {
        var w = openCards(["a", "b"]);
        list.listView.currentIndex = 0;
        waitForCards();
        gestureArea.swipeDownGesture(0);
        tryCompare(cardView, "state", "maximizedCard");
        compare(cardView.currentActiveWindow(), w["a"]);
        tryCompare(w["a"].userData, "windowState", WindowState.Maximized);
    }

    // As on the legacy phones, where the screen and the gesture area were one
    // touch panel: the swipe down came with any finger lifted in the area.
    function test_a_swipe_down_from_the_screen_opens_the_card_in_the_middle() {
        var w = openCards(["a", "b"]);
        list.listView.currentIndex = 0;
        waitForCards();
        // Next to the cards, on nothing that moves.
        mousePress(testCase, 20, 100);
        for (var i = 1; i <= 8; ++i) {
            mouseMove(testCase, 20, 100 + 85 * i);
            wait(20);
        }
        mouseRelease(testCase, 20, 780, Qt.LeftButton, Qt.NoModifier, 300);
        tryCompare(cardView, "state", "maximizedCard");
        compare(cardView.currentActiveWindow(), w["a"]);
        tryCompare(w["a"].userData, "windowState", WindowState.Maximized);
    }

    // LunaSysMgr had no downward throw: the card went back and was opened.
    // The finger is taken past the bottom of the screen, the one place a
    // card is pulled far enough down to be thrown here.
    function test_a_card_dragged_down_into_the_area_opens_and_is_not_thrown_away() {
        var w = openCards(["a"]);
        var p = w["a"].userData.mapToItem(testCase, w["a"].userData.width / 2, w["a"].userData.height / 2);
        mousePress(testCase, p.x, p.y);
        for (var i = 1; i <= 8; ++i) {
            mouseMove(testCase, p.x, p.y + 95 * i);
            wait(30);
        }
        verify(swipeDownIntoGestureArea.comingIn, "the finger is not on a swipe down");
        mouseRelease(testCase, p.x, p.y + 760, Qt.LeftButton, Qt.NoModifier, 300);
        tryCompare(w["a"].userData, "windowState", WindowState.Maximized);
        wait(500);
        compare(slowCompositor.closeRequests.length, 0, "the card was thrown away");
        compare(compositor.surfaceModel.count, 1);
    }

    // The card pulled down is the one opened, not the top one of its group.
    function test_a_card_pulled_down_from_its_group_is_the_one_opened() {
        var w = openCards(["a", "b"]);
        verify(list.cardGroupModel.moveWindow(w["b"], 0, 1));
        list.listView.currentIndex = 0;
        waitForCards();
        compare(layout(), "a [b]");
        var group = list.listView.itemAtIndex(0);
        var step = group.cardSpread * list.cardWindowWidth;
        // On the strip of a that shows beside b
        var p = group.mapToItem(testCase, step / 2, group.height / 2);
        mousePress(testCase, p.x, p.y);
        for (var i = 1; i <= 8; ++i) {
            mouseMove(testCase, p.x, p.y + 95 * i);
            wait(30);
        }
        verify(swipeDownIntoGestureArea.comingIn, "the finger is not on a swipe down");
        mouseRelease(testCase, p.x, p.y + 760, Qt.LeftButton, Qt.NoModifier, 300);
        tryCompare(cardView, "state", "maximizedCard");
        compare(cardView.currentActiveWindow().appId, "a");
        tryCompare(w["a"].userData, "windowState", WindowState.Maximized);
        compare(w["b"].userData.windowState, WindowState.Carded);
        compare(slowCompositor.closeRequests.length, 0, "a card was thrown away");
    }

    function test_a_swipe_down_on_an_open_card_does_nothing() {
        var w = openCard("a");
        gestureArea.swipeDownGesture(0);
        wait(300);
        compare(cardView.state, "maximizedCard");
        compare(w.userData.windowState, WindowState.Maximized);
    }

    function test_a_swipe_down_while_the_card_view_is_hidden_does_nothing() {
        var w = openCards(["a"]);
        windowManager.switchToDockMode();
        compare(cardView.visible, false);
        gestureArea.swipeDownGesture(0);
        wait(300);
        compare(w["a"].userData.windowState, WindowState.Carded);
        windowManager.switchToCardView();
    }

    function test_a_swipe_down_from_the_launcher_does_nothing() {
        var w = openCards(["a"]);
        windowManager.switchToLauncherView();
        gestureArea.swipeDownGesture(0);
        wait(300);
        compare(w["a"].userData.windowState, WindowState.Carded);
        windowManager.switchToCardView();
    }
}
