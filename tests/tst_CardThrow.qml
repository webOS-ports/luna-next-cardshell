import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * How a thrown card leaves, and how one that is not thrown goes back, as
 * LunaSysMgr did it, the same in webOS 2.2.4 and LunaCE: off the screen in
 * 300 ms easing out (cardDeleteDuration, OutCubic), back into its slot in
 * 200 ms easing out (slideAllGroups). A card pulled down is not thrown
 * away: it opens (tst_CardSwipeDown), as there was no downward throw.
 */
TestCase {
    id: testCase
    name: "CardThrow"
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
        property real closedAt: 0
        function closeWindow(window) { closeRequests.push(window); closedAt = Date.now(); }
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

    function cardY(window) {
        var w = window.userData;
        return w.mapToItem(cardView, 0, 0).y;
    }

    //! Drag the card under p by dy in 8 steps, and let go
    function pull(p, dy) {
        mousePress(cardView, p.x, p.y);
        for (var i = 1; i <= 8; ++i) {
            mouseMove(cardView, p.x, p.y + dy * i / 8);
            wait(30);
        }
        // Held still before letting go, so it is not a flick: the delay
        // is what moves the events' clock on.
        mouseRelease(cardView, p.x, p.y + dy, Qt.LeftButton, Qt.NoModifier, 300);
        return Date.now();
    }

    function centreOf(window) {
        var w = window.userData;
        return w.mapToItem(cardView, w.width / 2, w.height / 2);
    }

    // Pre3 pixels in this screen's, as CardWindowDelegate scales the shadow
    readonly property real k: Units.gu(1) / 10

    //! A flick up by `dy` Pre3 px at `speed` Pre3 px/s, in 8 moves: the
    //! events' clock is moved on by their delays, so the speed is exact.
    function flickUp(p, dy, speed) {
        var step = dy * k / 8, ms = Math.round(1000 * dy / speed / 8);
        mousePress(cardView, p.x, p.y);
        for (var i = 1; i <= 8; ++i)
            mouseMove(cardView, p.x, p.y - step * i, ms);
        mouseRelease(cardView, p.x, p.y - dy * k, Qt.LeftButton, Qt.NoModifier, 1);
    }

    function thrown(window) {
        wait(800);
        return slowCompositor.closeRequests.indexOf(window) >= 0;
    }

    // LunaSysMgr threw a card away on an upward flick that had come more
    // than 50 px, faster than 500 px/s and than 55000/distance px/s
    // (handleFlickGestureMinimized: cmn #50, cmn #500, movw #55000), in
    // webOS 2.2.4 and LunaCE alike; a flick faster than 1000 px/s threw it
    // however short, and a slower one never did.
    function test_a_short_quick_flick_does_not_throw_a_card() {
        var w = openCards(["a"]);
        // fast enough that only the 50 px stops it
        flickUp(centreOf(w["a"]), 45, 4000);
        verify(!thrown(w["a"]), "a 45 px flick threw the card");
    }

    function test_a_long_slow_flick_does_not_throw_a_card() {
        var w = openCards(["a"]);
        // long enough that only the 500 px/s stops it
        flickUp(centreOf(w["a"]), 200, 420);
        verify(!thrown(w["a"]), "a 200 px flick at 420 px/s threw the card");
    }

    function test_a_longer_flick_throws_a_card_at_600_px_s() {
        var w = openCards(["a"]);
        flickUp(centreOf(w["a"]), 150, 600);
        verify(thrown(w["a"]), "a 150 px flick at 600 px/s did not throw the card");
    }

    function test_a_flick_too_slow_for_its_length_does_not_throw_a_card() {
        var w = openCards(["a"]);
        // 55000/70 is 786 px/s
        flickUp(centreOf(w["a"]), 70, 650);
        verify(!thrown(w["a"]), "a 70 px flick at 650 px/s threw the card");
    }

    function test_a_flick_fast_enough_for_its_length_throws_a_card() {
        var w = openCards(["a"]);
        flickUp(centreOf(w["a"]), 70, 1000);
        verify(thrown(w["a"]), "a 70 px flick at 1000 px/s did not throw the card");
    }

    function test_a_card_thrown_up_leaves_in_300_ms() {
        var w = openCards(["a"]);
        var released = pull(centreOf(w["a"]), -640);
        tryVerify(function() { return slowCompositor.closeRequests.indexOf(w["a"]) >= 0; }, 3000, "no close was asked for");
        var took = slowCompositor.closedAt - released;
        // the animation alone is 300 ms
        verify(took >= 290 && took < 800, "the card took " + took + " ms to leave");
    }

    function test_a_card_not_thrown_goes_back_in_200_ms() {
        var w = openCards(["a"]);
        var y0 = cardY(w["a"]);
        var released = pull(centreOf(w["a"]), -150);
        var t0 = Date.now();
        while (Math.abs(cardY(w["a"]) - y0) > 0.5 && Date.now() - t0 < 2000) {
            wait(5);
        }
        var took = Date.now() - released;
        compare(slowCompositor.closeRequests.length, 0, "the card was thrown away");
        verify(took >= 130 && took < 600, "the card took " + took + " ms to go back");
    }
}
