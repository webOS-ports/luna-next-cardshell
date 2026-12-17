import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * A tap on a card of a group beside the one in the middle brings that group
 * to the middle and opens nothing, as LunaSysMgr did it, in webOS 2.2.4 and
 * LunaCE (CardWindowManager::handleTapGestureMinimized). It did nothing.
 *
 * On a phone, as on webOS 2.2.4, a tap on empty space beside the middle
 * group's column moves one group that way too, and one inside the column does
 * nothing (handleTapGestureMinimized: no hit, CardGroup::withinColumn).
 * LunaCE did nothing there; a tablet's is tst_CardTapBesideGroupTablet.
 *
 * Held there for the 500 ms a card is held to lift it, or held on a card of a
 * group beside the middle one, it moves one group that way, and lifts no card,
 * as on webOS 2.2.4 and LunaCE (handleTapAndHoldGestureMinimized).
 */
TestCase {
    id: testCase
    name: "CardTapSideGroup"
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

    //! A point on group `g`'s delegate, `dx` in from its left or right edge,
    //! in cardView's coordinates
    function edgeOf(g, fromRight, dx) {
        var item = list.listView.itemAtIndex(g);
        verify(item, "group " + g + " has no delegate");
        var x = fromRight ? list.cardWindowWidth - dx : dx;
        return item.mapToItem(cardView, x, item.height / 2);
    }

    function test_a_tap_on_the_group_to_the_left_brings_it_to_the_middle() {
        var w = openCards(["a", "b"]);
        compare(list.listView.currentIndex, 1);
        var p = edgeOf(0, true, 15);
        verify(p.x > 0 && p.x < cardView.width, "group a is off the screen at " + p.x);
        mouseClick(cardView, p.x, p.y);
        tryCompare(list.listView, "currentIndex", 0);
        wait(300);
        compare(cardView.state, "cardList");
        compare(w["a"].userData.windowState, WindowState.Carded);
        compare(w["b"].userData.windowState, WindowState.Carded);
    }

    function test_a_tap_on_the_group_to_the_right_brings_it_to_the_middle() {
        var w = openCards(["a", "b"]);
        list.listView.currentIndex = 0;
        waitForCards();
        var p = edgeOf(1, false, 15);
        verify(p.x > 0 && p.x < cardView.width, "group b is off the screen at " + p.x);
        mouseClick(cardView, p.x, p.y);
        tryCompare(list.listView, "currentIndex", 1);
        wait(300);
        compare(cardView.state, "cardList");
        compare(w["b"].userData.windowState, WindowState.Carded);
    }

    function test_a_tap_on_the_group_in_the_middle_still_opens_it() {
        var w = openCards(["a", "b"]);
        var c = w["b"].userData;
        var p = c.mapToItem(cardView, c.width / 2, c.height / 2);
        mouseClick(cardView, p.x, p.y);
        tryCompare(cardView, "state", "maximizedCard");
        compare(cardView.currentActiveWindow(), w["b"]);
    }

    // Empty space above the cards: they span the middle of the view.
    readonly property real emptyY: 80

    function centreGroup(g) {
        list.listView.currentIndex = g;
        waitForCards();
    }

    function test_a_tap_beside_the_middle_group_moves_one_group_that_way() {
        openCards(["a", "b", "c"]);
        centreGroup(1);
        mouseClick(cardView, 30, emptyY);
        tryCompare(list.listView, "currentIndex", 0);
        waitForCards();
        mouseClick(cardView, cardView.width - 30, emptyY);
        tryCompare(list.listView, "currentIndex", 1);
        waitForCards();
        mouseClick(cardView, cardView.width - 30, emptyY);
        tryCompare(list.listView, "currentIndex", 2);
        wait(300);
        compare(cardView.state, "cardList");
    }

    function test_a_tap_in_the_middle_group_s_column_does_nothing() {
        openCards(["a", "b", "c"]);
        centreGroup(1);
        var item = list.listView.currentItem;
        var left = item.mapToItem(cardView, 0, 0).x;
        mouseClick(cardView, left + 10, emptyY);
        mouseClick(cardView, left + list.cardWindowWidth - 10, emptyY);
        wait(500);
        compare(list.listView.currentIndex, 1);
        compare(cardView.state, "cardList");
    }

    function test_a_tap_beside_the_last_group_stays() {
        openCards(["a", "b"]);
        compare(list.listView.currentIndex, 1);
        mouseClick(cardView, cardView.width - 30, emptyY);
        wait(500);
        compare(list.listView.currentIndex, 1);
    }

    // A side card's own tap is one step, not that and a tap beside the
    // middle group as well.
    function test_a_tap_on_a_side_card_moves_one_group_only() {
        openCards(["a", "b", "c"]);
        compare(list.listView.currentIndex, 2);
        var p = edgeOf(1, true, 15);
        verify(p.x > 0 && p.x < cardView.width, "group b is off the screen at " + p.x);
        mouseClick(cardView, p.x, p.y);
        tryCompare(list.listView, "currentIndex", 1);
        wait(500);
        compare(list.listView.currentIndex, 1);
    }

    function test_a_drag_beside_the_group_is_not_a_tap() {
        openCards(["a", "b", "c"]);
        centreGroup(1);
        // down, on empty space: past a tap's threshold, and the strip does
        // not follow a vertical drag
        mousePress(cardView, 30, emptyY);
        for (var i = 1; i <= 5; ++i) {
            mouseMove(cardView, 30, emptyY + 8 * i);
            wait(20);
        }
        mouseRelease(cardView, 30, emptyY + 40);
        wait(500);
        compare(list.listView.currentIndex, 1);
    }

    //! Hold the mouse down at p until the middle group is not `from` any
    //! more, and say after how long, or -1 if it had not moved by `upTo` ms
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
        compare(findChild(list, "besideGroupTap").longPressThreshold, 0.5);
    }

    function test_a_hold_beside_the_middle_group_moves_one_group_that_way() {
        openCards(["a", "b", "c"]);
        centreGroup(1);
        // before the finger is lifted: it is the hold, not a tap
        var after = holdUntilMoved(Qt.point(30, emptyY), 1, 1500);
        verify(after >= 350 && after <= 650, "moved after " + after + " ms");
        compare(list.listView.currentIndex, 0);
        mouseRelease(cardView, 30, emptyY);
        wait(500);
        compare(list.listView.currentIndex, 0, "the release moved it again");
        waitForCards();
        after = holdUntilMoved(Qt.point(cardView.width - 30, emptyY), 0, 1500);
        verify(after >= 350 && after <= 650, "moved after " + after + " ms");
        mouseRelease(cardView, cardView.width - 30, emptyY);
        wait(500);
        compare(list.listView.currentIndex, 1);
        compare(cardView.state, "cardList");
    }

    function test_a_hold_beside_the_last_group_stays() {
        openCards(["a", "b"]);
        compare(list.listView.currentIndex, 1);
        mousePress(cardView, cardView.width - 30, emptyY);
        wait(900);
        mouseRelease(cardView, cardView.width - 30, emptyY);
        wait(300);
        compare(list.listView.currentIndex, 1);
    }

    function test_a_card_held_in_a_side_group_moves_one_group_and_is_not_lifted() {
        var w = openCards(["a", "b", "c"]);
        compare(list.listView.currentIndex, 2);
        var p = edgeOf(1, true, 15);
        verify(p.x > 0 && p.x < cardView.width, "group b is off the screen at " + p.x);
        var after = holdUntilMoved(p, 2, 1500);
        verify(after >= 0, "a hold on a side card did not move the strip");
        compare(list.listView.currentIndex, 1);
        compare(list.draggedWindow, null);
        verify(!w["b"].userData.Drag.active, "b was lifted");
        wait(300);
        mouseRelease(cardView, p.x, p.y);
        wait(500);
        compare(list.listView.currentIndex, 1, "the release moved it again");
        compare(cardView.state, "cardList");
        waitForCards();
        checkSettled();
        compare(layout(), "[a] | [b] | [c]");
    }

    function test_a_card_held_in_the_middle_group_still_lifts() {
        var w = openCards(["a", "b"]);
        var c = w["b"].userData;
        holdAt(c.mapToItem(cardView, c.width / 2, c.height / 2));
        compare(list.draggedWindow, w["b"]);
        compare(list.listView.currentIndex, 1);
    }
}
