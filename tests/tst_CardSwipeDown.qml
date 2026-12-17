import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0

import "../qml/CardView"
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

    CardView {
        id: cardView
        width: 480
        height: 800
        compositorInstance: slowCompositor
        gestureAreaInstance: gestureArea
        windowManagerInstance: windowManager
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
        // opened itself, not only current while the one before is open
        tryVerify(function() { return window.userData && window.userData.windowState === WindowState.Maximized; },
                  1000, appId + " did not open");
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
        return item.mapToItem(cardView, item.cardCentreX(card), item.height / 2);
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

    // Pull a card down from p by dy and let go, slowly enough not to flick.
    function pullDown(p, dy) {
        mousePress(cardView, p.x, p.y);
        for (var i = 1; i <= 10; ++i) {
            mouseMove(cardView, p.x, p.y + dy * i / 10);
            wait(30);
        }
        wait(200);
        mouseRelease(cardView, p.x, p.y + dy, Qt.LeftButton, Qt.NoModifier, 300);
    }

    // LunaSysMgr had no downward throw: a card dragged down into the gesture
    // area went back into place and was opened.
    function test_a_card_pulled_down_far_enough_opens_and_is_not_thrown_away() {
        var w = openCards(["a"]);
        // Far past the bottom of the card view: as far as the old code needed
        // to throw it away downwards.
        pullDown(cardCentre(0, 0), cardView.height);
        tryCompare(cardView, "state", "maximizedCard");
        tryCompare(w["a"].userData, "windowState", WindowState.Maximized);
        wait(500);
        compare(slowCompositor.closeRequests.length, 0, "the card was thrown away");
        compare(compositor.surfaceModel.count, 1);
    }

    function test_a_card_pulled_down_a_little_goes_back() {
        var w = openCards(["a"]);
        pullDown(cardCentre(0, 0), cardView.height * 0.15);
        wait(500);
        compare(cardView.state, "cardList");
        compare(w["a"].userData.windowState, WindowState.Carded);
        compare(slowCompositor.closeRequests.length, 0, "the card was thrown away");
        tryCompare(w["a"].userData, "y", 0);
    }

    // The card pulled down is the one opened, not the top one of its group.
    function test_a_card_pulled_down_from_its_group_is_the_one_opened() {
        var w = openCards(["a", "b"]);
        verify(list.cardGroupModel.moveWindow(w["b"], 0, 1));
        list.listView.currentIndex = 0;
        waitForCards();
        compare(layout(), "a [b]");
        var group = list.listView.itemAtIndex(0);
        // On the strip of a that shows beside b
        var strip = (group.cardCentreX(0) + group.cardCentreX(1)) / 2 - list.cardWindowWidth / 2;
        pullDown(group.mapToItem(cardView, strip, group.height / 2), cardView.height * 0.4);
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
