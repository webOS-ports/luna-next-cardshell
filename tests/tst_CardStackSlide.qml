import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * How the stack moves, as LunaSysMgr moved it, the same in webOS 2.2.4 and
 * LunaCE (CardWindowManager::slideAllGroups): the groups slide to the one
 * given in 300 ms (cardSlideDuration), close up the same way when one goes,
 * and a group's cards spread out in 200 ms, easing out. The list jumped to
 * a group given by code and the groups left jumped together; the cards of a
 * group moved at SmoothedAnimation's 200 px a second.
 */
TestCase {
    id: testCase
    name: "CardStackSlide"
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


    //! Sample f() every frame until it stops changing for 100 ms: how long
    //! it moved, and how many samples were well between its first and last
    function follow(f, start) {
        var from = f(), samples = [];
        var t0 = Date.now(), lastChange = t0, last = from;
        start();
        while (Date.now() - lastChange < 100 && Date.now() - t0 < 3000) {
            var v = f();
            samples.push(v);
            if (Math.abs(v - last) > 0.01) {
                last = v;
                lastChange = Date.now();
            }
            wait(5);
        }
        var to = last, between = 0;
        for (var i = 0; i < samples.length; ++i) {
            var share = (samples[i] - from) / (to - from);
            if (share > 0.1 && share < 0.9)
                ++between;
        }
        return { took: lastChange - t0, between: between, moved: Math.abs(to - from) };
    }

    function screenX(window) {
        return window.userData.mapToItem(cardView, 0, 0).x;
    }

    function test_the_list_slides_to_a_group_given_by_code() {
        var w = openCards(["a", "b", "c"]);
        var r = follow(function() { return list.listView.contentX; },
                       function() { list.listView.currentIndex = 0; });
        verify(r.moved > 100, "the list moved " + r.moved + " px");
        verify(r.between >= 3, "the list jumped (" + r.between + " frames on the way)");
        verify(r.took >= 200 && r.took < 1000, "the slide took " + r.took + " ms");
    }

    // A new card opens in the middle, as it did: slid to, it opened from the
    // side. LunaSysMgr brought it up from below the screen instead
    // (CardLoading), which the card view does not do.
    function test_a_new_card_is_not_slid_to() {
        var w = openCards(["a", "b"]);
        list.listView.currentIndex = 0;
        waitForCards();
        var r = follow(function() { return list.listView.contentX; },
                       function() { compositor.createFakeWindow("DummyWindow", { id: "c" }); });
        verify(r.moved > 100, "the list moved " + r.moved + " px");
        compare(r.between, 0, "the list slid to the new card");
        tryCompare(cardView, "state", "maximizedCard");
    }

    function test_the_groups_close_up_when_the_middle_one_goes() {
        var w = openCards(["a", "b", "c"]);
        list.listView.currentIndex = 1;
        waitForCards();
        var r = follow(function() { return screenX(w["c"]); },
                       function() { compositor.closeWindow(w["b"]); });
        verify(r.moved > 100, "the card on the right moved " + r.moved + " px");
        verify(r.between >= 3, "the card on the right jumped (" + r.between + " frames on the way)");
    }

    function test_a_group_spreads_out_in_200_ms() {
        var w = openCards(["a", "b", "c"]);
        verify(groups.moveWindow(w["b"], 0, 1));
        list.listView.currentIndex = 1;
        waitForCards();
        // The group of a and b comes to the middle, and spreads out: how
        // far b's card is shifted along from a's
        var card = w["b"].userData;
        while (card && card.shiftX === undefined)
            card = card.parent;
        verify(card, "b's card has no shiftX");
        var gap = function() { return card.shiftX; };
        var before = gap();
        var r = follow(gap, function() { list.listView.currentIndex = 0; });
        verify(gap() > before + 5, "the cards did not spread out");
        verify(r.took >= 150 && r.took < 700, "the cards took " + r.took + " ms to spread out");
    }

    // The groups left go straight to their new places when one is closed, and
    // the one that comes to the middle stays there: they went to the middle
    // and back, or too far and back.
    function centreOf(window) {
        var u = window.userData;
        return u.mapToItem(cardView, u.width / 2, 0).x;
    }
    //! The places each of reads gives over a slide, and its way checked
    function checkStraight(reads) {
        var was = reads.map(function(read) { return [read()]; });
        for (var start = Date.now(); Date.now() - start < 600; wait(10))
            for (var i = 0; i < reads.length; ++i) was[i].push(reads[i]());
        for (i = 0; i < reads.length; ++i) {
            var way = Math.sign(was[i][was[i].length - 1] - was[i][0]);
            for (var k = 1; k < was[i].length; ++k)
                verify((was[i][k] - was[i][k - 1]) * way > -1 && (way !== 0 || Math.abs(was[i][k] - was[i][0]) < 1),
                       "card " + i + " went back: " + was[i].map(Math.round).join(" "));
        }
        return was;
    }
    function test_groups_close_up_straight_data() {
        return [ { tag: "the first", close: 0, by: "throw" }, { tag: "the middle one", close: 1, by: "throw" },
                 { tag: "the last", close: 2, by: "throw" }, { tag: "the last, by its application", close: 2, by: "app" } ];
    }
    function test_groups_close_up_straight(data) {
        var all = openCards(["a", "b", "c"]), w = [all.a, all.b, all.c];
        list.listView.currentIndex = data.close;
        waitForCards();
        var closed = w.splice(data.close, 1)[0], before = w.map(centreOf);
        if (data.by === "app") compositor.closeWindow(closed);
        else list.throwAway(closed);
        var was = checkStraight(w.map(function(window) { return function() { return centreOf(window); }; }));
        for (var i = 0; i < w.length; ++i)
            fuzzyCompare(was[i][0], before[i], 1, "card " + i + " jumped");
        fuzzyCompare(centreOf(cardView.currentActiveWindow()), cardView.width / 2, 1);
    }

    // A card of a group that is not the middle one closes by itself: the
    // middle one stays, and the cards come to rest (waitForCards).
    function test_a_group_beside_closes_by_itself() {
        var w = openCards(["a", "b", "c"]);
        compositor.closeWindow(w.a);
        waitForCards();
        fuzzyCompare(centreOf(w.c), cardView.width / 2, 1);
    }

    // A starting application's card comes up in the middle at once; the
    // groups before it slide aside, those after it are already there.
    Component {
        id: loadingCard
        Item { property bool loadingCard: true; property string appId: "starting"; property var userData }
    }
    function test_a_loading_card_comes_up_in_the_middle() {
        var w = openCards(["a", "b"]);
        list.listView.currentIndex = 0;
        waitForCards();
        var card = loadingCard.createObject(testCase);
        list.addLoadingCard(card);
        var item = list.listView.currentItem;
        var was = checkStraight([function() { return item.mapToItem(cardView, item.width / 2, 0).x; },
                                 function() { return centreOf(w.a); }, function() { return centreOf(w.b); }]);
        list.removeLoadingCard(card);
        card.destroy();
        fuzzyCompare(was[0][0], cardView.width / 2, 1);
    }

    // A card dragged along the groups: the others slide out of its way, none
    // jumps a place, and the card goes on for as long as it is held there.
    function test_a_dragged_card_makes_no_group_jump_data() {
        return [
            { tag: "out of a pair to the right", sizes: [2, 1], from: 0, card: 1, way: 1, hold: 400, end: "[a] | [b] | [c]" },
            { tag: "out of a pair to the left", sizes: [2, 1], from: 0, card: 0, way: -1, hold: 400, end: "[a] | [b] | [c]" },
            { tag: "alone into the left group", sizes: [1, 1, 1], from: 1, card: 0, way: -1, hold: 400, end: "a [b] | [c]" },
            { tag: "the last into the left group", sizes: [1, 1, 1], from: 2, card: 0, way: -1, hold: 400, end: "[a] | b [c]" },
            { tag: "all the way right", sizes: [1, 1, 1], from: 0, card: 0, way: 1, hold: 3600, end: "[b] | [c] | [a]" },
            { tag: "all the way left", sizes: [1, 1, 1], from: 2, card: 0, way: -1, hold: 3600, end: "[c] | [a] | [b]" }
        ];
    }
    function test_a_dragged_card_makes_no_group_jump(data) {
        var all = openCards(["a", "b", "c"]);
        var w = [all.a, all.b, all.c];
        for (var g = 0, n = 0; g < data.sizes.length; n += data.sizes[g++])
            for (var c = 1; c < data.sizes[g]; ++c)
                verify(groups.moveWindow(w[n + c], g, c));
        list.listView.currentIndex = data.from;
        waitForCards();
        var held = groups.get(data.from).windowList.get(data.card).window;
        // where no card of its group covers it
        var x = centreOf(held) + (data.sizes[data.from] > 1 ? (data.card ? 40 : -90) : 0);
        mousePress(cardView, x, 400);
        tryVerify(function() { return list.draggedWindow === held; }, 2000, "the card was not lifted");
        var rest = w.filter(function(window) { return window !== held; }), was = rest.map(centreOf);
        var to = cardView.width / 2 + data.way * cardView.width * 0.46;
        for (var k = 1, start = Date.now(); Date.now() - start < data.hold; ++k) {
            if (k <= 8) mouseMove(cardView, x + (to - x) * k / 8, 400);
            wait(10);
            for (var i = 0; i < rest.length; ++i) {
                var now = centreOf(rest[i]);
                verify(Math.abs(now - was[i]) < list.cardWindowWidth / 2,
                       rest[i].appId + " jumped from " + Math.round(was[i]) + " to " + Math.round(now));
                was[i] = now;
            }
        }
        mouseRelease(cardView, to, 400);
        waitForCards();
        compare(layout(), data.end);
        fuzzyCompare(list.listView.currentItem.mapToItem(cardView, list.listView.currentItem.width / 2, 0).x, cardView.width / 2, 1);
    }
}
