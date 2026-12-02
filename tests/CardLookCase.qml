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

    function test_the_gap_between_groups() {
        var w = cardsShown(["a", "b", "c"], 1);
        var expected = gap * Units.gu(1) / 10;
        var a = edges(w[0]), b = edges(w[1]), c = edges(w[2]);
        fuzzyCompare(b.left - a.right, expected, 0.5);
        fuzzyCompare(c.left - b.right, expected, 0.5);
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
}
