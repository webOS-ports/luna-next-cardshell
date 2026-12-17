import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0
import LunaNext.Common 0.1

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * How a group's cards fan out, for tst_CardFan (phone) and tst_CardFanTablet,
 * as LunaSysMgr laid them out (CardGroup::calculateOpenedPositions; the
 * audit's layout-animation.md). Positions are in widths of a card from the
 * card in the middle of the screen, angles in degrees, both read off where
 * the cards are drawn.
 *
 * webOS 2.2.4: a card a third of a card from the next, around the second
 * card (the middle of two, at most the fourth from the end of five or more),
 * squeezed past a card and 50/480 to the right or 100/480 to the left, a card
 * on the right dropping a fifteenth of how far along it is and turning 16
 * degrees per card width (480 / 30). A three-card group on a Pre3 was at
 * -69.1 / 0 / +98.8 px, -3.7 / 0 / +5.3 degrees, with a card 296 px wide.
 *
 * LunaCE's TouchPad: 0.35 of that step, around the middle, no squeeze,
 * 1024 / 90 degrees per card width: 61.5 px and 1.33 degrees a card.
 *
 * Other groups are a pile: a card 10 Pre3 pixels from the next, straight.
 */
TestCase {
    id: testCase
    width: 480
    height: 800
    visible: true
    when: windowShown

    // "" for a phone, else a SettingsStub profile
    property string profile: ""
    // [{ tag, n, active, x: [...], angle: [...] }]: the expected fans
    property var fans: []
    // a group of five or more scrolls inside itself (a phone, as webOS 2.2.4)
    property bool scrolls: true
    // the step between fanned cards before any pinch, in card widths
    property real ownStep: 1 / 3
    // two cards at a pinched spread of 0.6: how far apart, in card widths
    property real pinched: 0.6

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
        cardView.quickLaunchUp = false;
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

    readonly property var groups: list ? list.cardGroupModel : null

    function init() {
        failOnWarning(/TypeError|ReferenceError|Unable to assign|Binding loop|is not declared/);
    }

    //! n cards in one group, the active-th the group's current card, in the
    //! card view, settled
    function oneGroup(n, active) {
        var windows = [];
        for (var i = 0; i < n; ++i)
            windows.push(openCard("app" + i));
        // carded before they are grouped: carding cards the current card,
        // and grouping moves which card that is
        cardView.setCurrentCardState(WindowState.Carded);
        compare(cardView.state, "cardList");
        for (i = 1; i < n; ++i)
            verify(groups.moveWindow(windows[i], 0, i));
        compare(groups.count, 1);
        groups.setCurrentCardInGroup(groups.get(0), active);
        settle(windows);
        return windows;
    }

    function settle(windows) {
        for (var i = 0; i < windows.length; ++i) {
            tryCompare(windows[i].userData, "windowState", WindowState.Carded);
            // a group off the screen has no delegate, and its card no size
            if (windows[i].userData.parent)
                tryCompare(windows[i].userData, "width", list.cardWindowWidth);
        }
        wait(700);
        waitForRendering(cardView);
    }

    //! Where card w is drawn: its centre, from the middle of the view, and
    //! the angle of its top edge
    function drawn(window) {
        var u = window.userData;
        var c = u.mapToItem(cardView, u.width / 2, u.height / 2);
        var a = u.mapToItem(cardView, 0, 0), b = u.mapToItem(cardView, u.width, 0);
        return { "x": c.x - cardView.width / 2, "y": c.y,
                 "angle": Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI };
    }

    function test_the_fan_data() { return fans; }
    function test_the_fan(data) {
        var w = oneGroup(data.n, data.active);
        var cardWidth = list.cardWindowWidth;
        var at = [];
        for (var i = 0; i < data.n; ++i)
            at.push(drawn(w[i]));
        // card 0 is never right of the anchor: no drop
        var base = at[0].y;
        for (i = 0; i < data.n; ++i) {
            fuzzyCompare(at[i].x / cardWidth, data.x[i], 0.002, data.tag + ": card " + i + " across");
            fuzzyCompare(at[i].angle, data.angle[i], 0.05, data.tag + ": card " + i + "'s angle");
            var drop = data.x[i] > 0 ? data.x[i] * cardWidth / 15 : 0;
            fuzzyCompare(at[i].y - base, drop, 0.6, data.tag + ": card " + i + "'s drop");
        }
    }

    //! Each group's cards' centres across the view, by group
    function groupLayouts(ws) {
        var out = [];
        for (var g = 0; g < ws.length; ++g)
            out.push(ws[g].map(function(w) { return Math.round(drawn(w).x); }).join(","));
        return out;
    }

    // While a finger moves the groups no group is fanned out, the one
    // passing the middle included; the middle one fans out once the finger
    // lets go. webOS 2.2.4 closed every fan on each move of the drag
    // (handleMouseMoveMinimized: animateClose) and opened the middle one
    // after it (slideAllGroups: animateOpen).
    function test_a_swipe_spreads_no_group_data() {
        return [ { tag: "to the group after", dir: -1 }, { tag: "to the group before", dir: 1 } ];
    }
    function test_a_swipe_spreads_no_group(data) {
        var w = [];
        for (var i = 0; i < 9; ++i)
            w.push(openCard("app" + i));
        cardView.setCurrentCardState(WindowState.Carded);
        // [app0 app1 app2] [app3 app4 app5] [app6 app7 app8]
        for (var g = 0; g < 3; ++g)
            for (i = 1; i < 3; ++i)
                verify(groups.moveWindow(w[g * 3 + i], g, i));
        compare(groups.count, 3);
        list.listView.currentIndex = 1;
        settle(w);
        var byGroup = [w.slice(0, 3), w.slice(3, 6), w.slice(6, 9)];
        verify(list.listView.currentItem.fanned, "the middle group is not fanned at rest");
        var fannedAt = groupLayouts([byGroup[1]])[0];

        var at = onTheFan(), x0 = at.x - data.dir * cardView.width * 0.3;
        mousePress(cardView, x0, at.y);
        var seenOther = false;
        for (var k = 1; k <= 30; ++k) {
            mouseMove(cardView, x0 + data.dir * k * cardView.width * 0.6 / 30, at.y, 16);
            if (!list.stripTracked) continue;
            for (g = 0; g < 3; ++g) {
                var item = list.listView.itemAtIndex(g);
                verify(!item || !item.fanned, "group " + g + " fanned out under the finger at step " + k);
            }
            if (list.listView.currentIndex !== 1) seenOther = true;
        }
        verify(seenOther, "the middle group did not change under the finger");
        wait(400);
        // closed up: the middle group's cards a pile
        var pile = groupLayouts([byGroup[list.listView.currentIndex]])[0].split(",").map(Number);
        verify(Math.abs(pile[2] - pile[0]) < list.cardWindowWidth / 6, "the group under the finger is not a pile: " + pile);
        mouseRelease(cardView, x0 + data.dir * cardView.width * 0.6, at.y, Qt.LeftButton, Qt.NoModifier, 16);
        settle(w);
        var middle = list.listView.currentIndex;
        compare(middle, 1 - data.dir, "the swipe did not move one group");
        verify(list.listView.currentItem.fanned, "the new middle group did not fan out");
        compare(groupLayouts([byGroup[middle]])[0], fannedAt, "the new middle group is not fanned as the old one was");
    }

    // The wave launcher coming up over a swipe across the cards (a thumb
    // from the corner, flat at first): the cards stop following the finger,
    // and go back to the group they were at when it took them along
    function test_the_cards_stay_under_a_quick_launch() {
        var w = [];
        for (var i = 0; i < 3; ++i)
            w.push(openCard("app" + i));
        cardView.setCurrentCardState(WindowState.Carded);
        compare(groups.count, 3);
        list.listView.currentIndex = 1;
        settle(w);
        var restX = list.listView.contentX;

        var y = cardView.height / 2, x0 = cardView.width * 0.8;
        mousePress(cardView, x0, y);
        for (var k = 1; k <= 20; ++k)
            mouseMove(cardView, x0 - k * cardView.width * 0.6 / 20, y, 16);
        verify(list.listView.dragging, "the list did not take the swipe");
        compare(list.listView.currentIndex, 2, "the swipe did not get past half a group");

        cardView.quickLaunchUp = true;
        tryCompare(list.listView, "currentIndex", 1);
        verify(!list.listView.dragging);
        var x = x0 - cardView.width * 0.6;
        for (k = 1; k <= 10; ++k)
            mouseMove(cardView, x - k * 10, y, 16);
        mouseRelease(cardView, x - 100, y, Qt.LeftButton, Qt.NoModifier, 16);
        tryVerify(function() { return !list.listView.moving; }, 2000);
        compare(list.listView.currentIndex, 1);
        fuzzyCompare(list.listView.contentX, restX, 1, "the cards are not back where they were");

        // and once it is gone, the list is the finger's again
        cardView.quickLaunchUp = false;
        mousePress(cardView, x0, y);
        for (k = 1; k <= 20; ++k)
            mouseMove(cardView, x0 - k * cardView.width * 0.6 / 20, y, 16);
        verify(list.listView.dragging);
        mouseRelease(cardView, x0 - cardView.width * 0.6, y, Qt.LeftButton, Qt.NoModifier, 16);
    }

    function test_other_groups_are_a_pile() {
        var w = [];
        for (var i = 0; i < 3; ++i)
            w.push(openCard("app" + i));
        verify(groups.moveWindow(w[1], 0, 1));
        verify(groups.moveWindow(w[2], 0, 2));
        w.push(openCard("app3"));
        cardView.setCurrentCardState(WindowState.Carded);
        compare(groups.count, 2);
        list.listView.currentIndex = 1;
        settle(w);
        var a = drawn(w[0]), b = drawn(w[1]), c = drawn(w[2]);
        // drawn smaller, but each card about its own middle
        fuzzyCompare(b.x - a.x, Units.gu(1), 0.5);
        fuzzyCompare(c.x - b.x, Units.gu(1), 0.5);
        fuzzyCompare(a.angle, 0, 0.01);
        fuzzyCompare(c.angle, 0, 0.01);
        fuzzyCompare(c.y, a.y, 0.5);
    }

    // A pinch starts from the step in use: a group's stored spread is 0 for
    // the device's own step, and with 0.1 stored the cards only began to
    // move once the fingers were more than three times as far apart. It
    // spreads them up to 0.6 of a card and closes them up to 0.1.
    function test_a_pinch_moves_the_cards_at_once() {
        compare(list.fanStep, ownStep);
        fuzzyCompare(list.pinchedSpread(0, 1.2), ownStep * 1.2, 1e-6, "a fifth wider");
        fuzzyCompare(list.pinchedSpread(0, 0.8), Math.max(0.1, ownStep * 0.8), 1e-6, "a fifth closer");
        fuzzyCompare(list.pinchedSpread(0, 0.1), 0.1, 1e-6, "closer than the closest");
        fuzzyCompare(list.pinchedSpread(0.5, 2), 0.6, 1e-6, "past the widest");
        fuzzyCompare(list.pinchedSpread(0.5, 0.9), 0.45, 1e-6, "from a pinched group");
        // the cards follow it, both ways
        var w = oneGroup(3, 2);
        var before = drawn(w[2]).x - drawn(w[1]).x;
        groups.get(0).spreadRatio = list.pinchedSpread(groups.get(0).spreadRatio, 1.2);
        wait(400);
        fuzzyCompare((drawn(w[2]).x - drawn(w[1]).x) / before, 1.2, 0.01, "the cards did not spread with the fingers");
        groups.get(0).spreadRatio = list.pinchedSpread(0, 0.8);
        wait(400);
        fuzzyCompare((drawn(w[2]).x - drawn(w[1]).x) / before, Math.max(0.1, ownStep * 0.8) / ownStep, 0.01,
                     "the cards did not close up with the fingers");
    }

    // A pinched spread is the step, wider or closer than the device's own
    // Two fingers going apart on a group spread it, through the view's own
    // PinchArea, its handler given the pinch as a declared parameter
    // (injected, it warned on every pinch).
    function test_two_fingers_spread_a_group() {
        oneGroup(3, 2);
        var c = Qt.point(cardView.width / 2, cardView.height / 2);
        var t = touchEvent(cardView);
        t.press(0, cardView, c.x - 40, c.y).press(1, cardView, c.x + 40, c.y).commit();
        for (var k = 1; k <= 10; ++k) {
            t.move(0, cardView, c.x - 40 - k * 6, c.y).move(1, cardView, c.x + 40 + k * 6, c.y).commit();
            wait(16);
        }
        t.release(0, cardView, c.x - 100, c.y).release(1, cardView, c.x + 100, c.y).commit();
        verify(groups.get(0).spreadRatio > ownStep, "the pinch did not spread the group: " + groups.get(0).spreadRatio);
    }

    function test_a_pinch_spreads_the_fan_wider() {
        var w = oneGroup(2, 1);
        var cardWidth = list.cardWindowWidth;
        groups.get(0).spreadRatio = 0.6;
        wait(400);
        fuzzyCompare((drawn(w[1]).x - drawn(w[0]).x) / cardWidth, pinched, 0.002, "spread by the pinch");
        groups.get(0).spreadRatio = 0.1;
        wait(400);
        fuzzyCompare((drawn(w[1]).x - drawn(w[0]).x) / cardWidth, 0.1, 0.002, "closed up by the pinch");
        groups.get(0).spreadRatio = 0;
        wait(400);
        fuzzyCompare((drawn(w[1]).x - drawn(w[0]).x) / cardWidth, ownStep, 0.002, "the device's own step");
    }

    // A pinch slides the cards apart or together, and only that: the drop
    // and the tilt stay those of the fan the device has. Taken from the
    // pinched place, the cards on the right went down as they spread.
    function test_a_pinch_moves_the_cards_only_across() {
        var w = oneGroup(4, 0);
        var still = Math.round(anchorNow());
        var before = [];
        for (var i = 0; i < 4; ++i)
            before.push(drawn(w[i]));
        verify(before[3].y > before[0].y + 1, "the fan has no drop to keep");
        var spreads = [0.6, 0.1];
        for (var k = 0; k < spreads.length; ++k) {
            groups.get(0).spreadRatio = spreads[k];
            wait(400);
            for (i = 0; i < 4; ++i) {
                if (i === still) continue;
                var now = drawn(w[i]);
                verify(Math.abs(now.x - before[i].x) > 0.5, "card " + i + " did not move across at " + spreads[k]);
                fuzzyCompare(now.y, before[i].y, 0.5, "card " + i + " moved up or down at " + spreads[k]);
                fuzzyCompare(now.angle, before[i].angle, 0.05, "card " + i + " turned at " + spreads[k]);
            }
        }
    }

    // Under the launcher the fan takes no drag: the launcher's pages do not
    // take a touch on its press, and the fan's drag took every swipe from
    // them (on the a3 the launcher's pages did not turn at all).
    function test_under_the_launcher_the_fan_takes_no_drag() {
        if (!scrolls) skip("a tablet's fan has no drag of its own");
        var w = oneGroup(6, 5);
        var p = anchorNow();
        cardView.launcherShown = true;
        try {
            verify(!list.fanScrolls, "the fan scrolls under the launcher");
            var at = onTheFan();
            slowDrag(at.x + cardView.width * 0.3, at.y, -cardView.width * 0.6);
            wait(400);
            compare(anchorNow(), p, "the fan under the launcher scrolled");
        } finally {
            cardView.launcherShown = false;
        }
        // and with the launcher gone it does again
        verify(list.fanScrolls, "the fan does not scroll once the launcher is gone");
    }

    function anchorNow() { return list.listView.currentItem.fanAnchor; }
    //! A drag that comes to rest before it lets go: not a flick
    function slowDrag(x, y, dx, eachMove) {
        mousePress(cardView, x, y);
        var dir = dx < 0 ? -1 : 1, done = 0, last = Math.abs(dx) - 3;
        while (done < last) {
            done = Math.min(last, done + 8);
            mouseMove(cardView, x + dir * done, y, 16);
            if (eachMove) eachMove(done);
        }
        for (var i = 0; i < 3; ++i) {
            done += 1;
            mouseMove(cardView, x + dir * done, y, 150);
            if (eachMove) eachMove(done);
        }
        mouseRelease(cardView, x + dir * done, y, Qt.LeftButton, Qt.NoModifier, 150);
    }
    //! A point on the middle of the screen, on the card the fan is laid out around
    function onTheFan() { return Qt.point(cardView.width / 2, cardView.height / 2); }

    // webOS 2.2.4: a horizontal drag on a group of five or more moves the
    // card its fan is laid out around, a position a third of the screen,
    // before it moves the groups. LunaCE and so a tablet: the groups move.
    function test_a_drag_scrolls_a_big_fan_first() {
        var w = oneGroup(6, 5);
        fuzzyCompare(anchorNow(), scrolls ? 3 : 2.5, 1e-6, "laid out around the current card at most n-3 / the middle");
        // the list takes the drag itself only where groups do not scroll
        compare(list.fanScrolls, scrolls);
        compare(list.listView.interactive, !scrolls);
        var groupX = list.listView.currentItem.mapToItem(cardView, 0, 0).x;
        var at = onTheFan();
        // A drag that only scrolls the fan leaves it fanned
        var big = list.listView.currentItem;
        slowDrag(at.x, at.y, cardView.width / 3, function(done) {
            if (scrolls) verify(big.fanned, "the fan closed up as it scrolled, at " + done + " px");
        });
        settle(w);
        fuzzyCompare(anchorNow(), scrolls ? 2 : 2.5, 0.03, "the fan did not move a card's place for a third of the screen");
        fuzzyCompare(list.listView.currentItem.mapToItem(cardView, 0, 0).x, groupX, 0.5, "the group moved");
        compare(w[5].userData.windowState, WindowState.Carded, "the drag opened a card");
        if (scrolls) {
            // drawn where its new anchor says: card 2 in the middle
            fuzzyCompare(drawn(w[2]).x, (2 - anchorNow()) * list.fanStep * list.cardWindowWidth, 0.5,
                         "card 2 is not where the fan's position puts it");
            // and back the other way
            slowDrag(at.x, at.y, -cardView.width / 6);
            settle(w);
            fuzzyCompare(anchorNow(), 2.5, 0.03, "a half position back");
        }
    }

    // At its end the fan stops and the groups move, in the same touch. On
    // a tablet the list's own drag moves the groups, as before.
    function test_past_its_end_the_drag_moves_the_groups() {
        if (!scrolls) skip("a tablet's groups move with the list's own drag, unchanged");
        var w = [];
        for (var i = 0; i < 6; ++i)
            w.push(openCard("app" + i));
        cardView.setCurrentCardState(WindowState.Carded);
        // [app0] [app1 .. app5]
        for (i = 2; i < 6; ++i)
            verify(groups.moveWindow(w[i], 1, i - 1));
        compare(groups.count, 2);
        list.listView.currentIndex = 1;
        groups.setCurrentCardInGroup(groups.get(1), 4);
        settle(w);
        fuzzyCompare(anchorNow(), scrolls ? 2 : 2, 1e-6);
        var at = onTheFan();
        // a third of the screen for the fan's one place, then the groups
        slowDrag(at.x - cardView.width * 0.45, at.y, cardView.width * 0.9);
        settle(w);
        compare(list.listView.currentIndex, 0, "the drag did not move to the group before");
        if (scrolls)
            fuzzyCompare(groups.get(1).fanPosition, 1, 1e-6, "the fan did not go to its end first");
    }

    // While a drag moves the groups past a big fan's end the fan stays the
    // middle group, closes up once (as every fan did while webOS 2.2.4's
    // groups moved) and does not spread again under the finger, the groups
    // follow the finger, and letting go moves nothing at once. Set from the
    // drag, the list's own position made the next group current half way,
    // the fan collapsed and spread again on every move, and the cards
    // flickered.
    function test_the_groups_follow_the_finger_without_flicker_data() {
        return [ { tag: "to the group after", dir: -1 }, { tag: "to the group before", dir: 1 } ];
    }
    function test_the_groups_follow_the_finger_without_flicker(data) {
        if (!scrolls) skip("a tablet's groups move with the list's own drag, unchanged");
        var w = [];
        for (var i = 0; i < 7; ++i)
            w.push(openCard("app" + i));
        cardView.setCurrentCardState(WindowState.Carded);
        // [app0] [app1 .. app5] [app6]
        for (i = 2; i < 6; ++i)
            verify(groups.moveWindow(w[i], 1, i - 1));
        compare(groups.count, 3);
        list.listView.currentIndex = 1;
        // the fan at the end the drag goes to: the groups move at once
        groups.setCurrentCardInGroup(groups.get(1), data.dir < 0 ? 4 : 0);
        settle(w);
        var big = list.listView.currentItem;
        var at = onTheFan(), x0 = at.x - data.dir * cardView.width * 0.4;
        // The group, not a card of it: its cards close up as it goes
        var before = big.mapToItem(cardView, 0, 0).x;
        mousePress(cardView, x0, at.y);
        var lastX = before, wasFanned = big.fanned, changes = 0;
        for (var k = 1; k <= 40; ++k) {
            mouseMove(cardView, x0 + data.dir * k * 8, at.y, 16);
            compare(list.listView.currentIndex, 1, "the middle group changed at " + (k * 8) + " px");
            if (big.fanned !== wasFanned) { ++changes; wasFanned = big.fanned; }
            verify(changes <= 1, "the fan closed and spread again at " + (k * 8) + " px");
            var x = big.mapToItem(cardView, 0, 0).x;
            verify((x - lastX) * data.dir >= -0.5, "the cards went back at " + (k * 8) + " px");
            lastX = x;
        }
        // well past the drag threshold: the groups follow the finger
        fuzzyCompare(lastX - before, data.dir * 320, 24, "the groups did not follow the finger");
        // and the group it brings in is there, on the screen
        var next = (data.dir < 0 ? w[6] : w[0]).userData;
        verify(!!next.parent && next.visible, "the group coming in is not drawn");
        var nx = next.mapToItem(cardView, next.width / 2, 0).x;
        verify(nx > 0 && nx < cardView.width, "the group coming in is off the screen, at " + nx);
        verify(!big.fanned, "the fan is still spread while the groups move");
        mouseRelease(cardView, x0 + data.dir * 320, at.y, Qt.LeftButton, Qt.NoModifier, 200);
        var justAfter = big.mapToItem(cardView, 0, 0).x;
        fuzzyCompare(justAfter, lastX, 8, "letting go jumped the cards");
        settle(w);
        compare(list.listView.currentIndex, 1 - data.dir, "not the group the finger brought to the middle");
        fuzzyCompare(list.stripOffset, 0, 0.5, "the groups did not slide into place");
    }

    // A drag from a lone card to a big fan beside it moves the groups all
    // the way, and the fan stays as it is. Half way the list made the fan
    // the middle group, the fan's own scroll came on and took the touch:
    // the list stopped between the two and the fan spread and closed
    // under the finger.
    function test_a_drag_from_a_lone_card_to_a_big_fan_data() {
        return [ { tag: "to the fan after", dir: -1 }, { tag: "to the fan before", dir: 1 } ];
    }
    function test_a_drag_from_a_lone_card_to_a_big_fan(data) {
        var w = [];
        for (var i = 0; i < 6; ++i)
            w.push(openCard("app" + i));
        cardView.setCurrentCardState(WindowState.Carded);
        // [app0] [app1 .. app5] or [app0 .. app4] [app5]
        var lone = data.dir < 0 ? 0 : 1, fan = 1 - lone;
        for (i = 1; i < 5; ++i)
            verify(groups.moveWindow(data.dir < 0 ? w[i + 1] : w[i], fan, i));
        compare(groups.count, 2);
        groups.setCurrentCardInGroup(groups.get(fan), 2);
        list.listView.currentIndex = lone;
        settle(w);
        compare(list.fanScrolls, false);
        var fanAt = groups.get(fan).fanPosition;
        var at = onTheFan(), x0 = at.x - data.dir * cardView.width * 0.4;
        mousePress(cardView, x0, at.y);
        for (var k = 1; k <= 40; ++k) {
            mouseMove(cardView, x0 + data.dir * k * cardView.width * 0.8 / 40, at.y, 16);
            compare(groups.get(fan).fanPosition, fanAt, "the fan moved under the drag at step " + k);
            verify(list.listView.interactive && !list.fanScrolls, "the fan's own scroll came on under the drag at step " + k);
        }
        mouseRelease(cardView, x0 + data.dir * cardView.width * 0.8, at.y, Qt.LeftButton, Qt.NoModifier, 16);
        settle(w);
        compare(list.listView.currentIndex, fan, "the drag did not bring the fan to the middle");
        compare(groups.get(fan).fanPosition, fanAt, "the fan moved");
        var g = list.listView.currentItem;
        fuzzyCompare(g.mapToItem(cardView, g.width / 2, 0).x, cardView.width / 2, 1, "the fan is not in the middle");
    }

    //! The left and right of card w as drawn, turned and scaled, across the view
    function edges(window) {
        var u = window.userData, xs = [];
        [[0, 0], [u.width, 0], [0, u.height], [u.width, u.height]].forEach(function(p) {
            xs.push(u.mapToItem(cardView, p[0], p[1]).x);
        });
        return { "left": Math.min.apply(null, xs), "right": Math.max.apply(null, xs) };
    }
    function spanOf(windows) {
        var left = Infinity, right = -Infinity;
        windows.forEach(function(w) { var e = edges(w); left = Math.min(left, e.left); right = Math.max(right, e.right); });
        return { "left": left, "right": right };
    }

    // The groups beside the middle one keep the gap between groups from its
    // cards as they are drawn, on either side, piles and all (LunaSysMgr's
    // m_leftWidth/m_rightWidth). A fan wider than the screen goes under the
    // groups beside it at the screen's edges.
    function test_the_groups_beside_keep_the_gap_data() {
        return [ { tag: "a fan of two between piles of three", side: 3, middle: 2 },
                 { tag: "a fan of six between lone cards", side: 1, middle: 6 } ];
    }
    function test_the_groups_beside_keep_the_gap(data) {
        var n = 2 * data.side + data.middle, w = [], i;
        for (i = 0; i < n; ++i)
            w.push(openCard("app" + i));
        cardView.setCurrentCardState(WindowState.Carded);
        // [left pile] [fan] [right pile], each group from its first card on
        var left = w.slice(0, data.side), fan = w.slice(data.side, data.side + data.middle),
            right = w.slice(data.side + data.middle);
        for (i = 1; i < data.side; ++i) verify(groups.moveWindow(left[i], 0, i));
        for (i = 1; i < data.middle; ++i) verify(groups.moveWindow(fan[i], 1, i));
        for (i = 1; i < data.side; ++i) verify(groups.moveWindow(right[i], 2, i));
        compare(groups.count, 3);
        list.listView.currentIndex = 1;
        groups.setCurrentCardInGroup(groups.get(1), 0);
        settle(w);
        var f = spanOf(fan), l = spanOf(left), r = spanOf(right);
        if (f.left >= 0)
            fuzzyCompare(f.left - l.right, list.groupGap, 1, "the gap on the left");
        else
            fuzzyCompare(l.right, -list.groupGap, 1, "the group on the left is not just off the screen");
        if (f.right <= cardView.width)
            fuzzyCompare(r.left - f.right, list.groupGap, 1, "the gap on the right");
        else
            fuzzyCompare(r.left, cardView.width + list.groupGap, 1, "the group on the right is not just off the screen");
    }

    // Groups of four or fewer have no scroll: the drag moves the groups.
    function test_a_drag_on_a_small_group_moves_the_groups() {
        var w = [];
        for (var i = 0; i < 5; ++i)
            w.push(openCard("app" + i));
        cardView.setCurrentCardState(WindowState.Carded);
        for (i = 2; i < 5; ++i)
            verify(groups.moveWindow(w[i], 1, i - 1));
        list.listView.currentIndex = 1;
        settle(w);
        compare(list.fanScrolls, false);
        verify(list.listView.interactive, "the list does not take drags");
        var at = onTheFan();
        // a flick, as the list's own drag moves one group for it
        mouseDrag(cardView, at.x - cardView.width * 0.4, at.y, cardView.width * 0.8, 0);
        settle(w);
        compare(list.listView.currentIndex, 0);
    }

    // A let-go at speed while the fan moves moves it on by the speed over a
    // thousand, in Pre3 pixels a second (CardGroup::flick); faster than
    // that while the groups move, one group.
    function test_a_flick_moves_the_fan_on() {
        if (!scrolls) skip("a tablet does not scroll a group");
        oneGroup(6, 5);
        var pre3 = Units.gu(1) / 10;
        // slower than a flick: stays
        list.__fanDragEnded(true, 200 * pre3, 0, list.listView.contentX);
        wait(50);
        fuzzyCompare(anchorNow(), 3, 1e-6, "a slow let-go moved the fan");
        list.__fanDragEnded(true, 1500 * pre3, 0, list.listView.contentX);
        wait(50);
        fuzzyCompare(anchorNow(), 1.5, 1e-4, "1500 Pre3 px/s to the right: 1.5 places back");
        list.__fanDragEnded(true, -5000 * pre3, 0, list.listView.contentX);
        wait(50);
        fuzzyCompare(anchorNow(), 3, 1e-6, "past the end");
        // two moves before the fan is laid out again: both count
        list.__scrollFan(cardView.width / 3);
        list.__scrollFan(cardView.width / 3);
        wait(50);
        fuzzyCompare(anchorNow(), 1, 1e-6, "a move was lost");
    }

    // A tap on a card of a big fan far from where it is laid out around
    // scrolls it three places that way and opens nothing (CardGroup::
    // shouldMaximizeOrScroll); near it, it opens.
    function test_a_tap_far_off_scrolls_the_fan() {
        if (!scrolls) skip("a tablet does not scroll a group");
        var w = oneGroup(6, 5);
        var g = list.listView.currentItem;
        compare(anchorNow(), 3);
        // card 1 by the bit of it that shows, at its left edge (card 0 is
        // past the screen's): more than one place before the anchor
        var c1 = w[1].userData.mapToItem(cardView, 6, w[1].userData.height / 2);
        verify(c1.x > 0, "card 1's edge is off the screen");
        mouseClick(cardView, c1.x, c1.y);
        settle(w);
        fuzzyCompare(anchorNow(), 1, 1e-6, "the fan did not scroll to its start");
        compare(cardView.state, "cardList", "a card opened");
        verify(!g.scrollsInsteadOfOpening(2), "card 2, next to the anchor, does not open");
        verify(g.scrollsInsteadOfOpening(5), "card 5, four places off, opens");
        wait(50);
        fuzzyCompare(anchorNow(), 3, 1e-6, "three places on, clamped");
    }

    // The tap rule where the fan has room to scroll, in a group of eight
    // (places 1 to 5): three places, opening from a place before to two after.
    function test_the_tap_rule_in_a_long_fan() {
        if (!scrolls) skip("a tablet does not scroll a group");
        oneGroup(8, 7);
        var g = list.listView.currentItem;
        compare(anchorNow(), 5);
        verify(g.scrollsInsteadOfOpening(0), "card 0 from place 5");
        wait(50);
        compare(anchorNow(), 2, "three places back");
        verify(!g.scrollsInsteadOfOpening(1), "card 1, a place before, opens");
        verify(!g.scrollsInsteadOfOpening(4), "card 4, two after, opens");
        verify(g.scrollsInsteadOfOpening(5), "card 5, three after");
        wait(50);
        compare(anchorNow(), 5, "three places on");
        verify(!g.scrollsInsteadOfOpening(4), "card 4, a place before, opens");
        verify(g.scrollsInsteadOfOpening(3), "card 3, two before");
        wait(50);
        compare(anchorNow(), 2, "three places back again");
    }

    // The anchor card stays in the middle when the group widens while it is
    // the current one: a pinch, or a card joining it. The list did not
    // apply its changed range, and the fan was left where the narrower
    // group had been put.
    function test_the_anchor_card_stays_in_the_middle_as_the_group_widens_data() {
        return [ { tag: "a pinch" }, { tag: "a card joining" } ];
    }
    function test_the_anchor_card_stays_in_the_middle_as_the_group_widens(data) {
        var w = oneGroup(3, 2);
        if (data.tag === "a pinch") {
            groups.get(0).spreadRatio = 0.6;
        } else {
            w.push(openCard("app3"));
            cardView.setCurrentCardState(WindowState.Carded);
            verify(groups.moveWindow(w[3], 0, 3));
            compare(groups.count, 1);
            groups.setCurrentCardInGroup(groups.get(0), 3);
        }
        settle(w);
        var g = list.listView.currentItem;
        var anchor = g.mapToItem(cardView, g.anchorX, 0).x - cardView.width / 2;
        fuzzyCompare(anchor, 0, 0.5, "the anchor card is off the middle");
    }

    // The middle group's middle card, or the middle of two, is in the middle
    // of the screen, however lopsided the fan.
    function test_the_anchor_card_is_in_the_middle() {
        var w = oneGroup(3, 2);
        var x = fans.filter(function(f) { return f.n === 3; })[0].x;
        for (var i = 0; i < 3; ++i)
            if (x[i] === 0)
                fuzzyCompare(drawn(w[i]).x, 0, 0.5);
    }
}
