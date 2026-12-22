import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * What an application's window is told about its size (changeSize, which
 * becomes a configure event). It is told where its card ends up, never the
 * size the card has while it is animated there, and once for a cards area
 * that changes height over several frames, as it does when the notification
 * bar slides in. A client that sets up its output again for every size, as
 * Waydroid does, otherwise unmaps and maps its window several times a second.
 * Run against luneos-components' compositor mock.
 */
TestCase {
    name: "ClientWindowSize"
    width: 480
    height: 800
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
        maximizedCardTopMargin: 24
        compositorInstance: compositor
        gestureAreaInstance: gestureArea
        windowManagerInstance: windowManager
    }

    // A window that keeps every size it was told.
    Component {
        id: recordingWindow
        Item {
            property string type: "_WEBOS_WINDOW_TYPE_CARD"
            property string appId
            property var windowProperties
            property var userData
            property var told: []
            signal exposedChanged(bool exposed)
            function takeFocus() { focus = true; }
            function changeSize(size) { told.push(size.width + "x" + size.height); }
        }
    }

    function openCard(appId) {
        var window = recordingWindow.createObject(cardView, { appId: appId, windowProperties: {} });
        compositor.surfaceModel.append({ obj: window });
        compositor.surfaceMapped(window);
        tryCompare(cardView, "state", "maximizedCard");
        tryCompare(window.userData, "height", cardView.height - cardView.maximizedCardTopMargin);
        return window;
    }

    function distinct(list) {
        return list.filter(function (size, at) { return list.indexOf(size) === at; });
    }

    function cleanup() {
        while (compositor.surfaceModel.count > 0) {
            var window = compositor.surfaceModel.get(0).obj;
            compositor.surfaceModel.remove(0);
            compositor.surfaceUnmapped(window);
            window.destroy();
        }
        windowManager.switchToCardView();
        cardView.height = 800;
    }

    // Opening: the card grows from its place in the stack, the window is
    // only ever told the size of the open card.
    function test_opening_tells_the_open_size_only() {
        var window = openCard("org.test.open");
        wait(300);
        compare(distinct(window.told), ["480x776"]);
    }

    // The notification bar slides in: five heights in five frames, one size told.
    function test_a_sliding_area_is_told_once() {
        var window = openCard("org.test.slide");
        wait(300);
        window.told = [];

        for (var step = 1; step <= 5; step++) {
            cardView.height = 800 - step * 8;
            wait(16);
        }
        tryCompare(window.told, "length", 1);
        wait(300);
        compare(window.told, ["480x736"]);
    }

    // The area changes while the card is still opening: no size on the way.
    function test_a_change_while_opening_tells_no_size_on_the_way() {
        var window = recordingWindow.createObject(cardView, { appId: "org.test.early", windowProperties: {} });
        compositor.surfaceModel.append({ obj: window });
        compositor.surfaceMapped(window);
        tryCompare(cardView, "state", "maximizedCard");
        cardView.height = 760;
        wait(600);

        var sizes = distinct(window.told);
        for (var at = 0; at < sizes.length; at++)
            verify(sizes[at] === "480x776" || sizes[at] === "480x736", "told " + sizes[at]);
        compare(window.told[window.told.length - 1], "480x736");
    }

    // Fullscreen takes the whole area.
    function test_fullscreen_is_told_the_whole_area() {
        var window = openCard("org.test.full");
        window.windowProperties = { "LuneOS_fullscreen": "true" };
        tryCompare(cardView, "state", "fullscreenCard");
        wait(600);
        compare(window.told[window.told.length - 1], "480x800");
    }
}
