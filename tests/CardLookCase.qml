import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0
import LunaNext.Common 0.1

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * How the card view looks, for tst_CardLook (phone) and tst_CardLookTablet.
 *
 * The gap between the cards of two groups, as drawn: 10 px on webOS 2.2.4
 * (hard-coded in layoutGroups and slideAllGroups), 30 on LunaCE's TouchPad
 * (GapBetweenCardGroups), in Pre3 and TouchPad pixels, which are gu(1)/10.
 * It was gu(2), between the groups before the side ones are scaled down.
 *
 * No card shadows while the launcher is up, as LunaSysMgr turned them off
 * (slotLauncherVisible), in 2.2.4 and LunaCE.
 *
 * On a tablet every card but the active one - the middle group's current card
 * - is at 0.8 brightness, faded in 300 ms easing out, as on LunaCE
 * (CardWindow::setDimm); 2.2.4 dimmed none, nor does a phone.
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
    // The gap between groups in Pre3 / TouchPad pixels
    property real gap
    // Cards but the active one dimmed
    property bool dims: false
    // A card's width and height as drawn, as a share of the view's: the
    // middle group's, and a side group's
    property real activeScale
    property real sideScale
    // A held card keeps its shadow (LunaCE)
    property bool heldShadow: false
    // Where the reorder edges start, as a share of the view's width
    property real reorderEdge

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

    readonly property var groups: list ? list.cardGroupModel : null

    //! Cards in groups of their own, in the card view, settled, group
    //! `middle` in the middle
    function cardsShown(appIds, middle) {
        var windows = [];
        for (var i = 0; i < appIds.length; ++i)
            windows.push(openCard(appIds[i]));
        cardView.setCurrentCardState(WindowState.Carded);
        compare(cardView.state, "cardList");
        list.listView.currentIndex = middle;
        settle(windows);
        return windows;
    }

    function settle(windows) {
        for (var i = 0; i < windows.length; ++i)
            tryCompare(windows[i].userData, "width", list.cardWindowWidth);
        // the slide and the side groups' scale: 300 ms
        wait(600);
        waitForRendering(cardView);
    }

    function edges(window) {
        var w = window.userData;
        return { "left": w.mapToItem(cardView, 0, w.height / 2).x,
                 "right": w.mapToItem(cardView, w.width, w.height / 2).x };
    }

    function shadowOf(window) {
        var slot = window.userData.parent;
        verify(slot && slot.objectName === "cardSlot", window.appId + " is not in its slot");
        return findChild(slot.parent, "cardShadow");
    }

    function dimOf(window) {
        var slot = window.userData.parent;
        verify(slot && slot.objectName === "cardSlot", window.appId + " is not in its slot");
        var dim = findChild(slot, "cardDim");
        verify(dim, "no dimming over " + window.appId);
        return dim.visible ? dim.opacity : 0;
    }

    function test_the_gap_between_groups() {
        var w = cardsShown(["a", "b", "c"], 1);
        var expected = gap * Units.gu(1) / 10;
        var a = edges(w[0]), b = edges(w[1]), c = edges(w[2]);
        fuzzyCompare(b.left - a.right, expected, 0.5);
        fuzzyCompare(c.left - b.right, expected, 0.5);
    }

    function test_the_cards_size() {
        var w = cardsShown(["a", "b", "c"], 1);
        var middle = edges(w[1]), side = edges(w[0]);
        fuzzyCompare(middle.right - middle.left, list.width * activeScale, 0.5, "the middle group's card");
        fuzzyCompare(side.right - side.left, list.width * sideScale, 0.5, "a side group's card");
        var card = w[1].userData;
        var top = card.mapToItem(cardView, 0, 0).y, bottom = card.mapToItem(cardView, 0, card.height).y;
        fuzzyCompare(bottom - top, list.height * activeScale, 0.5, "the middle group's card's height");
    }

    function holdMiddleCard(w) {
        var card = w[1].userData;
        var at = card.mapToItem(cardView, card.width / 2, card.height / 2);
        mousePress(cardView, at.x, at.y);
        tryVerify(function() { return list.draggedWindow === w[1]; }, 2000, "the hold lifted no card");
        mouseMove(cardView, at.x - 20, at.y);
        return at;
    }

    function test_the_held_card_s_shadow() {
        var w = cardsShown(["a", "b", "c"], 1);
        holdMiddleCard(w);
        var shadow = findChild(cardView, "draggedCardShadow");
        verify(shadow);
        compare(shadow.visible, heldShadow, "a shadow under the held card");
        if (heldShadow) {
            var card = w[1].userData;
            var tl = shadow.mapToItem(card, 0, 0), br = shadow.mapToItem(card, shadow.width, shadow.height);
            var scale = card.width / cardView.width;
            var around = Units.gu(2) * scale, down = Units.gu(0.5) * scale;
            fuzzyCompare(-tl.x, around, 0.01, "left");
            fuzzyCompare(br.x - card.width, around, 0.01, "right");
            fuzzyCompare(-tl.y, around - down, 0.01, "top");
            fuzzyCompare(br.y - card.height, around + down, 0.01, "bottom");
        }
        mouseRelease(cardView);
        verify(!shadow.visible, "the shadow went with the drag");
    }

    // Just inside the edge, and just outside it
    function test_the_reorder_edges() {
        var w = cardsShown(["a", "b", "c"], 1);
        var at = holdMiddleCard(w);
        var edge = list.width * reorderEdge;
        var moveTo = function(x) {
            for (var i = 1; i <= 5; ++i) {
                mouseMove(cardView, at.x + (x - at.x) * i / 5, at.y);
                wait(20);
            }
            at = Qt.point(x, at.y);
        };
        moveTo(edge + 3);
        compare(list.__reorderZone, 0, "a little right of the left edge");
        moveTo(list.width - edge - 3);
        compare(list.__reorderZone, 0, "a little left of the right edge");
        moveTo(list.width - edge + 3);
        compare(list.__reorderZone, 1, "in the right edge");
        mouseRelease(cardView);
    }

    function test_no_shadows_while_the_launcher_is_up() {
        var w = cardsShown(["a", "b"], 1);
        for (var i = 0; i < w.length; ++i)
            compare(shadowOf(w[i]).opacity, 1, w[i].appId + "'s shadow");
        cardView.launcherShown = true;
        for (i = 0; i < w.length; ++i)
            compare(shadowOf(w[i]).opacity, 0, w[i].appId + "'s shadow under the launcher");
        cardView.launcherShown = false;
        for (i = 0; i < w.length; ++i)
            compare(shadowOf(w[i]).opacity, 1, w[i].appId + "'s shadow after the launcher");
    }

    function test_every_card_but_the_active_one_is_dimmed() {
        var on = dims ? 0.2 : 0;
        var w = cardsShown(["a", "b", "c"], 1);
        fuzzyCompare(dimOf(w[0]), on, 0.001);
        fuzzyCompare(dimOf(w[1]), 0, 0.001);
        fuzzyCompare(dimOf(w[2]), on, 0.001);
        list.listView.currentIndex = 0;
        settle(w);
        fuzzyCompare(dimOf(w[0]), 0, 0.001);
        fuzzyCompare(dimOf(w[1]), on, 0.001);
    }

    function test_in_a_group_only_its_current_card_is_not_dimmed() {
        var on = dims ? 0.2 : 0;
        var w = cardsShown(["a", "b"], 1);
        // a on top of b's group, its current card
        verify(groups.moveWindow(w[0], 1, 1));
        compare(groups.count, 1);
        settle(w);
        compare(groups.get(0).currentCardInGroup, 1);
        fuzzyCompare(dimOf(w[0]), 0, 0.001);
        fuzzyCompare(dimOf(w[1]), on, 0.001);
        groups.setCurrentCardInGroup(groups.get(0), 0);
        settle(w);
        fuzzyCompare(dimOf(w[0]), on, 0.001);
        fuzzyCompare(dimOf(w[1]), 0, 0.001);
    }

    function test_the_dimming_fades() {
        if (!dims)
            skip("a phone dims nothing");
        var w = cardsShown(["a", "b", "c"], 0);
        fuzzyCompare(dimOf(w[2]), 0.2, 0.001);
        list.listView.currentIndex = 2;
        // c brightens; when it is done, and whether it went through the middle
        var t0 = Date.now(), done = -1, between = false;
        while (Date.now() - t0 < 1500) {
            var d = dimOf(w[2]);
            if (d > 0.02 && d < 0.18) between = true;
            if (d < 0.001) { done = Date.now() - t0; break; }
            wait(5);
        }
        verify(done >= 0, "c never brightened");
        verify(between, "c brightened at once");
        verify(done >= 180 && done <= 700, "c brightened in " + done + " ms");
        // easing out: most of the way in the first third
        list.listView.currentIndex = 0;
        t0 = Date.now();
        var first = -1;
        while (Date.now() - t0 < 1500) {
            if (first < 0 && dimOf(w[2]) > 0.002) first = Date.now();
            if (first >= 0 && Date.now() - first >= 100) break;
            wait(5);
        }
        verify(dimOf(w[2]) > 0.12, "only at " + dimOf(w[2]).toFixed(3) + " 100 ms in");
    }
}
