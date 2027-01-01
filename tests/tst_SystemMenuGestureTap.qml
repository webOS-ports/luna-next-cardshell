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
 * A swipe up closes the menu and reaches the card as well; back closes the menu
 * and does not. All three as SystemUiController::handleKeyEvent had them in
 * webOS 2.2.4 and LunaCE.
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
            onSwipeLeftGesture: (modifiers) => testCase.cardsArea.backHandler(modifiers)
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
        function onSwipeUpGesture(modifiers) { testCase.cardUps++; }
    }
    Connections {
        target: windowManager
        function onBackAction(modifiers) { testCase.cardBacks++; }
    }

    // CardsArea's name for the status bar, for its backHandler
    property Item statusBarInstance: statusBar
    // and for Circle Search
    property QtObject circleSearchOverlay: QtObject {
        property string phase: "idle"
        function back() { phase = "idle"; }
    }
    // And for the on-screen keyboard: none here, see tst_KeyboardBack
    property QtObject overlaysManagerInstance: QtObject {
        function dismissKeyboard() { return false; }
    }

    TestCase {
        id: testCase
        name: "SystemMenuGestureTap"
        when: windowShown

        property int cardTaps: 0
        property int cardUps: 0
        property int cardBacks: 0
        property QtObject cardsArea: null

        // CardsArea needs the whole shell, so its backHandler is taken from the
        // source and run here, on this file's windowManager and status bar.
        function loadBackHandler() {
            var xhr = new XMLHttpRequest();
            xhr.open("GET", Qt.resolvedUrl("../qml/CardsArea.qml"), false);
            xhr.send();
            var found = /\n    function backHandler\(modifiers\) \{\n[\s\S]*?\n    \}\n/.exec(xhr.responseText);
            verify(found, "no backHandler in CardsArea.qml");
            return Qt.createQmlObject("import QtQuick 2.0\nQtObject {" + found[0] + "}", windowManager);
        }

        function initTestCase() {
            cardsArea = loadBackHandler();
            cardConnections.target = gestureArea;
        }

        function init() {
            failOnWarning(/TypeError|ReferenceError/);
            tryVerify(function () { return statusBar.systemMenu !== null; });
            compare(statusBar.systemMenu.state, "hidden");
            compare(windowManager.nbRegisteredTapActions(), 0);
            cardTaps = 0;
            cardUps = 0;
            cardBacks = 0;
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

        // A real swipe: from the middle of the gesture area, quick and straight
        function swipe(dx, dy) {
            var x = gestureArea.width / 2, y = gestureArea.height / 2;
            mousePress(gestureArea, x, y);
            for (var i = 1; i <= 5; i++)
                mouseMove(gestureArea, x + dx * i / 5, y + dy * i / 5, 5);
            mouseRelease(gestureArea, x + dx, y + dy);
        }

        function test_swipe_up_closes_the_menu_and_reaches_the_card() {
            openMenu();
            swipe(0, -200);
            compare(statusBar.systemMenu.state, "hidden");
            compare(cardUps, 1);
            compare(windowManager.nbRegisteredTapActions(), 0);
            swipe(0, -200);
            compare(statusBar.systemMenu.state, "hidden", "a swipe up opened the menu");
            compare(cardUps, 2);
        }

        function test_back_closes_the_menu_only() {
            openMenu();
            swipe(-200, 0);
            compare(statusBar.systemMenu.state, "hidden");
            compare(cardBacks, 0, "back reached the card too");
            compare(windowManager.nbRegisteredTapActions(), 0);
            swipe(-200, 0);
            compare(cardBacks, 1, "the next back did not reach the card");
        }

        function test_back_closes_circle_search_only() {
            circleSearchOverlay.phase = "result";
            swipe(-200, 0);
            compare(circleSearchOverlay.phase, "idle");
            compare(cardBacks, 0, "back reached the card too");
            swipe(-200, 0);
            compare(cardBacks, 1, "the next back did not reach the card");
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
