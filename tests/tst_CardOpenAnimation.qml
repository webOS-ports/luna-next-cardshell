import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * How a card opens and goes back into the stack: as LunaSysMgr did it, the
 * same in webOS 2.2.4 and LunaCE. A card opened in 300 ms, easing out
 * (OutQuart, cardMaximizeDuration), went back into its slot in 200 ms, also
 * easing out (OutCubic, slideAllGroups), and fullscreen was a maximize to the
 * screen's bounds: one move, not y, then height, then width.
 */
TestCase {
    id: testCase
    name: "CardOpenAnimation"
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

    CardView {
        id: cardView
        width: 480
        height: 800
        compositorInstance: compositor
        gestureAreaInstance: gestureArea
        windowManagerInstance: windowManager
        // Under a status bar, as in CardsArea
        maximizedCardTopMargin: 30
    }

    readonly property Item list: findChild(cardView, "cardGroupListView")

    function init() {
        failOnWarning(/TypeError|ReferenceError|Unable to assign/);
    }

    function cleanup() {
        while (compositor.surfaceModel.count > 0)
            compositor.closeWindow(compositor.surfaceModel.get(0).obj);
        windowManager.switchToCardView();
    }

    function openCard(appId) {
        compositor.createFakeWindow("DummyWindow", { id: appId });
        var window = compositor.surfaceModel.get(compositor.surfaceModel.count - 1).obj;
        tryVerify(function() { return cardView.currentActiveWindow() === window; }, 1000, appId + " did not come forward");
        tryCompare(cardView, "state", "maximizedCard");
        tryCompare(window.userData, "width", list.width);
        return window;
    }

    //! The card's delegate, which is what moves
    function delegateOf(window) {
        var slot = window.userData.parent;
        verify(slot && slot.objectName === "cardSlot", "the card is not in its slot");
        return slot.parent;
    }

    //! How long `prop` of `item` takes to get to `to`, sampled every frame,
    //! and whether it was ahead of a straight line all through the first half
    //! of that, as an animation easing out is (linear is on the line).
    function track(item, prop, to, start) {
        var from = item[prop], samples = [];
        var t0 = Date.now();
        start();
        while (Math.abs(item[prop] - to) > 0.5 && Date.now() - t0 < 3000) {
            samples.push({ t: Date.now() - t0, v: item[prop] });
            wait(5);
        }
        var end = Date.now() - t0;
        // Timed from the first frame it moved in: it starts on a frame. By
        // more than half a pixel, as at the end: a first frame can move it
        // by a hair, which is no start.
        var moved = samples.filter(function(s) { return Math.abs(s.v - from) > 0.5; });
        var begin = moved.length ? moved[0].t : 0;
        var took = end - begin;
        var early = moved.filter(function(s) { return s.t - begin <= took * 0.5; });
        var ahead = early.length > 0 && early.every(function(s) {
            return (s.v - from) / (to - from) > (s.t - begin) / took + 0.05;
        });
        var trace = early.map(function(s) { return (s.t - begin) + ":" + ((s.v - from) / (to - from)).toFixed(2); }).join(" ");
        return { took: took, ahead: ahead, early: early.length, trace: "took " + took + " ms; " + trace };
    }

    function test_a_card_opens_in_300_ms_easing_out() {
        var w = openCard("a");
        cardView.setCurrentCardState(WindowState.Carded);
        var d = delegateOf(w);
        tryCompare(d, "width", list.cardWindowWidth);
        wait(100);

        var r = track(d, "width", list.width, function() { cardView.setCurrentCardState(WindowState.Maximized); });
        // Within half a pixel of the end, which OutQuart is 80 % of the way in
        verify(r.took >= 200 && r.took < 600, "opening took " + r.took + " ms");
        verify(r.early > 0, "no frame in the first half");
        verify(r.ahead, "the card did not ease out: " + r.trace);
    }

    function test_a_card_goes_back_in_200_ms_easing_out() {
        var w = openCard("a");
        var d = delegateOf(w);
        var r = track(d, "width", list.cardWindowWidth, function() { cardView.setCurrentCardState(WindowState.Carded); });
        // Within half a pixel of the end, which OutCubic is 85 % of the way in
        verify(r.took >= 140 && r.took < 500, "going back took " + r.took + " ms");
        verify(r.early > 0, "no frame in the first half");
        verify(r.ahead, "the card did not ease out: " + r.trace);
    }

    function test_fullscreen_is_one_move() {
        var w = openCard("a");
        var d = delegateOf(w);
        var y0 = d.y, h0 = d.height;
        verify(y0 > 0, "a maximized card starts below the status bar");
        cardView.setCurrentCardState(WindowState.Fullscreen);
        // y and height together, not y first and the height after it
        var t0 = Date.now();
        while (d.y >= y0 && Date.now() - t0 < 1000)
            wait(5);
        verify(d.y < y0, "the card did not move up");
        verify(d.height > h0, "y moved, the height not yet");
        tryCompare(d, "y", 0, 1000);
        tryCompare(d, "height", list.height, 1000);
    }
}
