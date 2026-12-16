import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1

import "../qml/StatusBar"
import "../qml/WindowManager"

/*
 * A tap on the gesture area closes the open system menu, and does only that:
 * the card underneath stays as it is. The gesture area is over the status bar
 * and takes the press, so the bar's own outside-tap area never sees it; the
 * menu registers a tap action instead, as the notifications and alerts do.
 *
 * The real StatusBar, WindowManager and LunaGestureArea, stacked as in
 * CardsArea. An Item is the root, not the TestCase, so mouse events arrive.
 */
Item {
    id: root
    width: 480
    height: 800

    // What CardShell and CardsArea give the status bar by name.
    property QtObject orientationHelper: QtObject {
        property int orientationAngle: 0
        property bool displayOn: true
        property real height: 800
    }
    QtObject {
        id: lockScreenStandIn
        property bool locked: false
        property bool visible: locked
    }
    property QtObject lockScreen: lockScreenStandIn
    property QtObject dockMode: QtObject { property bool visible: false }
    property QtObject compositor: null
    property QtObject airplaneModeService: QtObject {
        property bool active: false
        property bool inProgress: false
        property string modeText: "Turn on Airplane Mode"
        function toggle() {}
    }
    property QtObject hardwareKeyboardStatus: QtObject {
        property bool hardwareCapsLock: false
    }
    property QtObject preferences: QtObject {
        property bool rotationLock: false
        property bool rotationInvalid: false
        property int rotationLockAngle: 0
        property string locale: "en_us"
        property bool muteSound: false
    }
    property QtObject launcherInstance: QtObject {
        property bool fullLauncherVisible: false
        property bool justTypeLauncherActive: false
        function launchApplication(id, params) {}
    }
    Item {
        id: gestureHandlerStandIn
        signal screenEdgeFlickEdgeTop(bool timeout, point pos)
    }

    WindowManager {
        id: windowManager
        anchors.fill: parent
        property bool gesturesEnabled: true
        state: "normal"
        states: State { name: "normal" }
        gestureAreaInstance: gestureArea
        gestureHandlerInstance: gestureHandlerStandIn

        StatusBar {
            id: statusBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: barHeight
            z: 2
            windowManagerInstance: windowManager
            gestureHandlerInstance: gestureHandlerStandIn
        }

        LunaGestureArea {
            id: gestureArea
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: Units.gu(4)
            z: 3
        }
    }

    // CardView's condition: a tap reaches the card only with no tap action.
    // Connected once the rest is up, as CardView is when the lock screen goes:
    // WindowManager has to count the tap actions first.
    Connections {
        id: cardConnections
        target: null
        function onTapGesture() {
            if (windowManager.nbRegisteredTapActionsBeforeTap === 0)
                testCase.cardTaps++;
        }
    }

    TestCase {
        id: testCase
        name: "SystemMenuGestureTap"
        when: windowShown

        property int cardTaps: 0

        function initTestCase() {
            cardConnections.target = gestureArea;
        }

        function init() {
            failOnWarning(/TypeError|ReferenceError/);
            tryVerify(function () { return statusBar.systemMenu !== null; });
            compare(statusBar.systemMenu.state, "hidden");
            compare(windowManager.nbRegisteredTapActions(), 0);
            cardTaps = 0;
        }

        function cleanup() {
            lockScreenStandIn.locked = false;
            statusBar.hideSystemMenu();
            tryCompare(statusBar.systemMenu, "visible", false);
        }

        function openMenu() {
            statusBar.systemMenu.toggleState();
            tryCompare(statusBar.systemMenu, "opacity", 1);
            verify(statusBar.systemMenu.visible);
        }

        function tapGestureArea() {
            mouseClick(gestureArea, 20, gestureArea.height / 2);
        }

        function test_tap_closes_the_menu_only() {
            openMenu();
            tapGestureArea();
            compare(statusBar.systemMenu.state, "hidden");
            compare(cardTaps, 0, "the tap reached the card too");
            tryCompare(statusBar.systemMenu, "visible", false);

            tapGestureArea();
            compare(cardTaps, 1, "the next tap did not reach the card");
        }

        // Closed another way, it must not leave an action to eat the next tap.
        function test_outside_tap_leaves_no_action() {
            openMenu();
            mouseClick(windowManager, 5, windowManager.height - gestureArea.height - 5);
            compare(statusBar.systemMenu.state, "hidden");
            compare(windowManager.nbRegisteredTapActions(), 0);
            tapGestureArea();
            compare(cardTaps, 1);
        }

        // The lock screen hides the menu and brings it back on unlock.
        function test_locked_and_unlocked() {
            openMenu();
            lockScreenStandIn.locked = true;
            compare(windowManager.nbRegisteredTapActions(), 0);
            lockScreenStandIn.locked = false;
            compare(windowManager.nbRegisteredTapActions(), 1);
            tapGestureArea();
            compare(statusBar.systemMenu.state, "hidden");
            compare(cardTaps, 0);
        }
    }
}
