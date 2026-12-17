import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * Moving cards around the card view by holding and dragging them, end to end
 * with real mouse input: CardWindowWrapper's MouseArea, the DropAreas of
 * CardGroupListView and the group model.
 *
 * The invariant that matters to the user: whatever happens during a drag,
 * afterwards every card is back in exactly one slot of a group, with that
 * slot's shadow under it. A card left in the drag container, or a slot left
 * without its card, is the "card and its shadow came apart" bug - and
 * throwing the empty shadow away closed the card that belonged to it.
 */
TestCase {
    id: testCase
    name: "CardDrag"
    width: 480
    height: 800
    // A TestCase is hidden by default, and a hidden MouseArea gets no input.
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

    CardView {
        id: cardView
        width: 480
        height: 800
        compositorInstance: compositor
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
        // a phone's group of five or more has the fan's drag instead
        verify(list.listView.interactive || list.fanScrolls, "the list is still frozen");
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

    // Where the finger is, in the outer fifth of the view on the left
    function leftEdge(y) { return Qt.point(cardView.width / 10, y); }

    //! The layouts the groups go through over `ms`, each one once
    function watchLayouts(ms) {
        var seen = [layout()], at = [Date.now()];
        var t0 = Date.now();
        while (Date.now() - t0 < ms) {
            wait(10);
            var now = layout();
            if (now !== seen[seen.length - 1]) {
                seen.push(now);
                at.push(Date.now());
            }
        }
        return { "layouts": seen, "at": at };
    }

    // Into the left edge and straight back: one step, into the group on
    // the left, on top of it (LunaSysMgr's moveReorderSlotLeft).
    function test_drag_card_onto_a_neighbour_joins_its_group() {
        openCards(["a", "b", "c"]);
        compare(layout(), "[a] | [b] | [c]");
        compare(list.listView.currentIndex, 2);

        var from = cardCentre(2, 0);
        holdAt(from);
        mouseMove(cardView, from.x - 40, from.y);
        wait(20);
        var edge = leftEdge(from.y);
        mouseMove(cardView, edge.x, edge.y);
        wait(20);
        mouseMove(cardView, cardView.width / 2, from.y);
        compare(layout(), "[a] | b [c]");
        // It stays there, the finger held still: the group it went into came
        // to the middle, under the finger, and that is no reason to move on.
        var seen = watchLayouts(1500);
        compare(seen.layouts.join(" / "), "[a] | b [c]");
        mouseRelease(cardView);

        compare(layout(), "[a] | b [c]");
        checkSettled();
    }

    // Held at the edge it goes on, a step at a time: down its group, out of
    // it, into the next one, until it is alone at the start of the list.
    // A step within a group waits 350 ms, one between groups 500 ms.
    function test_held_at_the_edge_the_card_steps_place_by_place() {
        openCards(["a", "b", "c"]);
        var from = cardCentre(2, 0);
        holdAt(from);
        mouseMove(cardView, from.x - 40, from.y);
        wait(20);
        var edge = leftEdge(from.y);
        mouseMove(cardView, edge.x, edge.y);
        var seen = watchLayouts(3500);
        mouseRelease(cardView);

        compare(seen.layouts.join(" / "),
                "[a] | [b] | [c] / [a] | b [c] / [a] | [c] b / [a] | [c] | [b] / a [c] | [b] / [c] a | [b] / [c] | [a] | [b]");
        var waits = [500, 350, 500, 500, 350];
        for (var i = 0; i < waits.length; ++i) {
            var took = seen.at[i + 2] - seen.at[i + 1];
            verify(took >= waits[i] - 20 && took < waits[i] + 250,
                   "step " + (i + 2) + " came " + took + " ms after the one before, not " + waits[i]);
        }
        compare(layout(), "[c] | [a] | [b]");
        checkSettled();
    }

    // In the middle of the view the card only changes its place in its own
    // group, to the one under the finger (moveReorderSlotCenter).
    function test_drag_within_a_group_changes_its_place() {
        // One group "a b c d", d on top. Grouped before the card view shows,
        // so that no card is off the screen, its delegate gone, mid-shrink.
        var w = {};
        var ids = ["a", "b", "c", "d"];
        for (var i = 0; i < ids.length; ++i) {
            w[ids[i]] = openCard(ids[i]);
            if (i > 0)
                verify(groups.moveWindow(w[ids[i]], 0, i));
        }
        compare(layout(), "a b c [d]");
        list.listView.currentIndex = 0;
        cardView.setCurrentCardState(WindowState.Carded);
        compare(cardView.state, "cardList");
        waitForCards();

        // Hold d, the top card, and move it to where b is the top card under
        // the finger: d goes right above b.
        var group = list.listView.itemAtIndex(0);
        // on b's strip, three quarters of the way to c's edge
        var bLeft = group.cardCentreX(1) - list.cardWindowWidth / 2;
        var cLeft = group.cardCentreX(2) - list.cardWindowWidth / 2;
        // d by its left side: fanned out, its middle is in the right edge
        // zone, where a held card steps out of its group
        var dLeft = group.cardCentreX(3) - list.cardWindowWidth / 2;
        var from = group.mapToItem(cardView, dLeft + 0.2 * list.cardWindowWidth, group.height / 2);
        verify(from.x < cardView.width * 4 / 5, "d's left side is in the right edge zone");
        var to = group.mapToItem(cardView, bLeft + 0.75 * (cLeft - bLeft), group.height / 2);
        verify(to.x > cardView.width / 5, "the place above b is in the left edge");
        holdAt(from);
        dragTo(from, to);
        mouseRelease(cardView);

        compare(layout(), "a b [d] c");
        checkSettled();
    }

    // A held card that passes another card in its group takes that card's
    // place, and the fan is laid out again around it, the cards making room
    // (LunaSysMgr's moveReorderSlotCenter: CardGroup::moveActiveCard
    // compares the held card's x with the others', then the group is laid
    // out again, 350 ms OutCubic). The place under the finger, which the
    // fan's cards cover several deep, never changed in a fan.
    function test_a_held_card_passing_another_takes_its_place_data() {
        // current: the card the fan is built around; held, by the strip of
        // it that shows; passed: the card it goes past
        return [ { tag: "to the left", dir: -1, current: 4, held: 3, passed: 2, strip: -0.35,
                   before: "a b c d [e]", after: "a b [d] c e" },
                 { tag: "to the right", dir: 1, current: 0, held: 2, passed: 3, strip: -0.35,
                   before: "[a] b c d e", after: "a b d [c] e" } ];
    }
    function test_a_held_card_passing_another_takes_its_place(data) {
        var names = ["a", "b", "c", "d", "e"], w = {};
        for (var i = 0; i < 5; ++i)
            w[names[i]] = openCard(names[i]);
        cardView.setCurrentCardState(WindowState.Carded);
        for (i = 1; i < 5; ++i)
            verify(groups.moveWindow(w[names[i]], 0, i));
        groups.setCurrentCardInGroup(groups.get(0), data.current);
        list.listView.currentIndex = 0;
        waitForCards();
        compare(layout(), data.before);
        var passed = w[names[data.passed]].userData;
        var middleOf = function(u) { return u.mapToItem(cardView, u.width / 2, u.height / 2); };
        var angleOf = function(u) {
            var a = u.mapToItem(cardView, 0, 0), b = u.mapToItem(cardView, u.width, 0);
            return Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI;
        };
        var group = list.listView.currentItem;
        var from = group.mapToItem(cardView, group.cardCentreX(data.held) + data.strip * list.cardWindowWidth,
                                   group.height / 2);
        holdAt(from);
        compare(list.draggedWindow, w[names[data.held]]);
        // the held card is the current one now, and the fan is laid out
        // around it
        wait(400);
        var passedBefore = middleOf(passed), angleBefore = angleOf(passed);
        // until its middle is past the other card's
        var held = w[names[data.held]].userData;
        var to = Qt.point(from.x + (passedBefore.x - middleOf(held).x) + data.dir * 20, from.y);
        verify(to.x > cardView.width / 5 && to.x < cardView.width * 4 / 5, "the drag went into an edge");
        dragTo(from, to);
        compare(layout(), data.after, "the held card did not take the other's place");
        // the other card made room: it moved into the held card's old place
        // and turned with it
        var passedNow = middleOf(passed);
        verify((passedNow.x - passedBefore.x) * -data.dir > 40, "it did not move over: " + passedBefore.x + " -> " + passedNow.x);
        verify((angleOf(passed) - angleBefore) * -data.dir > 2, "it did not turn with its new place");
        mouseRelease(cardView, to.x, to.y);
        compare(layout(), data.after);
        checkSettled();
    }

    // A card turned in its fan comes out straight when it is lifted, with
    // the point under the finger still under it (LunaSysMgr's reorder: rot 0
    // under the finger). Placed by its corner it jumped by the turn.
    function test_a_turned_card_lifts_straight_under_the_finger() {
        var w = openCards(["a", "b", "c"]);
        verify(groups.moveWindow(w["b"], 0, 1));
        verify(groups.moveWindow(w["c"], 0, 2));
        list.listView.currentIndex = 0;
        waitForCards();
        var card = w["c"].userData;
        var a = card.mapToItem(cardView, 0, 0), b = card.mapToItem(cardView, card.width, 0);
        verify(Math.abs(b.y - a.y) > 5, "c is not turned in its fan");
        // a third of the way in from its left, on its middle line
        var finger = card.mapToItem(cardView, card.width / 3, card.height / 2);
        holdAt(finger);
        compare(list.draggedWindow, w["c"]);
        a = card.mapToItem(cardView, 0, 0);
        b = card.mapToItem(cardView, card.width, 0);
        fuzzyCompare(b.y, a.y, 0.5, "the lifted card is still turned");
        var held = card.mapToItem(cardView, card.Drag.hotSpot.x, card.Drag.hotSpot.y);
        fuzzyCompare(held.x, finger.x, 1, "the card moved across from under the finger");
        fuzzyCompare(held.y, finger.y, 1, "the card moved up or down from under the finger");
        mouseRelease(cardView, finger.x, finger.y);
        checkSettled();
    }

    function test_drag_out_past_the_end_makes_a_group() {
        var w = openCards(["a", "b"]);
        verify(groups.moveWindow(w["b"], 0, 1));
        compare(layout(), "a [b]");
        waitForCards();

        var from = cardCentre(0, 1);
        holdAt(from);
        dragTo(from, Qt.point(cardView.width - 5, from.y));
        mouseRelease(cardView);

        compare(layout(), "[a] | [b]");
        checkSettled();
    }

    function test_release_puts_the_card_back_where_it_was() {
        openCards(["a", "b"]);
        var from = cardCentre(1, 0);
        holdAt(from);
        // A little way up, over nothing new
        dragTo(from, Qt.point(from.x, from.y - 60));
        mouseRelease(cardView);

        compare(layout(), "[a] | [b]");
        checkSettled();
    }

    // LunaSysMgr slid a card let go of back into its place, 300 ms easing
    // out (handleMouseReleaseReorder, slideAllGroups at cardSlideDuration,
    // OutQuart), in webOS 2.2.4 and LunaCE alike. It jumped there.
    function test_a_card_let_go_slides_back_into_its_place() {
        var w = openCards(["a", "b"]);
        var card = w["b"].userData;
        var from = cardCentre(1, 0);
        var home = card.mapToItem(cardView, 0, 0).y;
        holdAt(from);
        dragTo(from, Qt.point(from.x, from.y - 150));
        var away = card.mapToItem(cardView, 0, 0).y;
        verify(away < home - 100, "the card did not follow the finger up");
        mouseRelease(cardView, from.x, from.y - 150);

        var t0 = Date.now(), samples = [], arrived = -1, shadowOff = 0;
        while (Date.now() - t0 < 1500) {
            var y = card.mapToItem(cardView, 0, 0).y;
            // its shadow with it, not waiting in its place
            var shadow = card.parent && card.parent.objectName === "cardSlot"
                       ? findChild(card.parent.parent, "cardShadow") : null;
            if (shadow) {
                var c = shadow.mapToItem(cardView, shadow.width / 2, shadow.height / 2).y;
                var off = Math.abs(c - card.mapToItem(cardView, 0, card.height / 2).y);
                shadowOff = Math.max(shadowOff, off);
            }
            samples.push({ t: Date.now() - t0, p: (y - away) / (home - away) });
            if (Math.abs(y - home) < 0.5) { arrived = Date.now() - t0; break; }
            wait(5);
        }
        var trace = samples.map(function(s) { return s.t + ":" + s.p.toFixed(2); }).join(" ");
        verify(arrived >= 0, "never back in its place: " + trace);
        verify(shadowOff < 20, "the shadow was " + shadowOff.toFixed(0) + " px from the card");
        // Within half a pixel, which OutQuart is about 85 % of the way in
        verify(arrived > 180, "back after " + arrived + " ms, a jump: " + trace);
        verify(arrived < 600, "back after " + arrived + " ms: " + trace);
        // easing out: well ahead of a straight line early on, timed from
        // the frame it first moved in (it starts on a frame)
        var moved = samples.filter(function(s) { return s.p > 0.005; });
        verify(moved.length > 0, "it never moved: " + trace);
        var begin = moved[0].t, took = arrived - begin;
        var early = moved.filter(function(s) { return s.t - begin <= took / 3; });
        verify(early.every(function(s) { return s.p > (s.t - begin) / took + 0.1; }), "it did not ease out: " + trace);
        checkSettled();
    }

    function test_closing_the_dragged_card_ends_the_drag() {
        var w = openCards(["a", "b", "c"]);
        var from = cardCentre(2, 0);
        holdAt(from);
        mouseMove(cardView, from.x - 30, from.y);

        compositor.closeWindow(w["c"]);
        tryCompare(list, "draggedWindow", null);
        mouseRelease(cardView);

        compare(layout(), "[a] | [b]");
        checkSettled();
    }

    function test_a_new_card_ends_the_drag() {
        openCards(["a", "b"]);
        var from = cardCentre(1, 0);
        holdAt(from);
        mouseMove(cardView, from.x - 30, from.y);

        openCard("n");
        compare(list.draggedWindow, null);
        mouseRelease(cardView);
        cardView.setCurrentCardState(WindowState.Carded);
        checkSettled();
    }

    function test_leaving_the_card_view_ends_the_drag() {
        var w = openCards(["a", "b"]);
        var from = cardCentre(1, 0);
        holdAt(from);
        mouseMove(cardView, from.x - 30, from.y);

        windowManager.switchToLockscreen();
        compare(list.draggedWindow, null);
        mouseRelease(cardView);
        windowManager.switchToCardView();
        checkSettled();
    }

    function test_drag_is_refused_when_there_is_nowhere_to_go() {
        openCards(["a"]);
        var from = cardCentre(0, 0);
        mousePress(cardView, from.x, from.y);
        wait(1000);
        compare(list.draggedWindow, null);
        mouseRelease(cardView);
        checkSettled();

        openCard("b");
        cardView.setCurrentCardState(WindowState.Carded);
        list.enableDragnDrop = false;
        from = cardCentre(1, 0);
        mousePress(cardView, from.x, from.y);
        wait(1000);
        compare(list.draggedWindow, null);
        mouseRelease(cardView);
        checkSettled();
    }

    // An open app that goes away takes the card view back to its cards,
    // and its group with it, without the layout fighting itself.
    function test_closing_an_open_card() {
        var w = openCards(["a", "b"]);
        cardView.setCurrentCard(w["b"]);
        cardView.setCurrentCardState(WindowState.Maximized);
        tryCompare(cardView, "state", "maximizedCard");
        compositor.closeWindow(w["b"]);
        tryCompare(cardView, "state", "cardList");
        compare(layout(), "[a]");
        waitForCards();
        checkSettled();
    }

    // A window can be in the card list before its wrapper exists: the
    // group's delegate has to pick the wrapper up when it comes.
    function test_wrapper_made_after_the_card_is_listed() {
        openCards(["a"]);
        var window = earlyWindow.createObject(cardView, { appId: "late" });
        compositor.surfaceModel.append({ obj: window });
        wait(50);
        compositor.surfaceMapped(window);
        tryCompare(cardView, "state", "maximizedCard");
        cardView.setCurrentCardState(WindowState.Carded);
        compare(layout(), "[a] | [late]");
        checkSettled();
        compositor.surfaceModel.remove(compositor.surfaceModel.count - 1);
        window.destroy();
    }
}
