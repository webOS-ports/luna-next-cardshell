import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1
import WebOSCoreCompositor 1.0

import "../qml/CardView"
import "../qml/WindowStateStub.js" as WindowState

/*
 * A tablet's card corners: tst_CardCornerRadius with the TouchPad's profile,
 * where the radius is 0.8 grid units: the corner a TouchPad's cards show,
 * cut by 2 to 3 screen pixels in card view.
 */
TestCase {
    id: testCase
    name: "CardCornerRadiusTablet"
    width: 480
    height: 800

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

    // Made once the profile is set: the stub's settings do not notify
    Component {
        id: cardViewComponent
        CardView {
            width: 1024
            height: 768
            compositorInstance: compositor
            gestureAreaInstance: gestureArea
            windowManagerInstance: windowManager
        }
    }
    property Item cardView

    // The profile is process-wide: this file is the tablet's (see run-tests.sh)
    function initTestCase() {
        verify(Settings.setProfile("tp"));
        compare(Units.gu(1), 10);
        verify(Settings.tabletUi);
        cardView = cardViewComponent.createObject(testCase);
    }

    function cleanup() {
        while (compositor.surfaceModel.count > 0)
            compositor.closeWindow(compositor.surfaceModel.get(0).obj);
        windowManager.switchToCardView();
    }

    // The TouchPad's cards went through LunaSysMgr's corner shader, whose
    // corner is far tighter than the 25 px of its software path: 8 px here
    function test_radius_follows_the_card() {
        compare(cardView.cornerRadius, Units.gu(0.8));

        compositor.createFakeWindow("DummyWindow", { id: "org.test.radius" });
        var window = compositor.surfaceModel.get(compositor.surfaceModel.count - 1).obj;
        tryCompare(cardView, "state", "maximizedCard");
        var wrapper = window.userData;

        // Maximized, the window is screen wide: the full radius.
        tryCompare(wrapper, "width", cardView.width);
        compare(wrapper.cornerRadius, Units.gu(0.8));

        // Carded, it is a scaled-down picture of the window.
        cardView.setCurrentCardState(WindowState.Carded);
        tryVerify(function() { return wrapper.width < cardView.width; });
        var scale = findChild(cardView, "cardGroupListView").cardScale;
        tryVerify(function() { return wrapper.width === cardView.width * scale; });
        fuzzyCompare(wrapper.cornerRadius, Units.gu(0.8) * scale, 0.001);
    }
}
