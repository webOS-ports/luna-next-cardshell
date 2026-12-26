import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1

import "../qml/WindowManager"

/*
 * Back with the on-screen keyboard up closes the keyboard and does only that;
 * the next back reaches the card. With no keyboard, back is back.
 *
 * The real KeyboardOverlay and LunaGestureArea, and CardsArea's own backHandler.
 */
Item {
    id: root
    width: 480
    height: 800

    QtObject {
        id: inputMethodStandIn
        property rect panelRect: Qt.rect(0, 0, 0, 0)
        property int deactivated: 0
        // As the input method answers it: the panel window is unmapped, and the
        // last rectangle stays behind.
        function deactivate() {
            deactivated++;
            panelWindow.surface.hasContent = false;
        }
    }

    QtObject {
        id: compositorStandIn
        property ListModel surfaceModel: ListModel {}
        property QtObject inputMethod: inputMethodStandIn
        property var closed: []
        function closeWindow(window) { closed = closed.concat([window]); }
    }

    property Item overlaysManagerInstance: KeyboardOverlay {
        parent: root
        width: root.width
        height: root.height - gestureArea.height
        compositorInstance: compositorStandIn
    }

    component KeyboardWindow: Item {
        property bool isPopup: false
        property QtObject surface: QtObject { property bool hasContent: false }
        function changeSize(size) {}
    }
    KeyboardWindow { id: panelWindow }
    KeyboardWindow { id: popupWindow; isPopup: true }

    property QtObject statusBarInstance: QtObject {
        property bool systemMenuVisible: false
        function hideSystemMenu() { systemMenuVisible = false; }
    }
    // Circle Search, which has back first where backHandler knows of it
    property QtObject circleSearchOverlay: QtObject {
        property string phase: "idle"
    }
    property QtObject windowManager: QtObject {
        signal backAction(int modifiers)
        onBackAction: testCase.cardBacks++
    }

    LunaGestureArea {
        id: gestureArea
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: Units.gu(4)
        onSwipeLeftGesture: (modifiers) => testCase.cardsArea.backHandler(modifiers)
    }

    TestCase {
        id: testCase
        name: "KeyboardBack"
        when: windowShown

        property int cardBacks: 0
        property QtObject cardsArea: null

        // As tst_SystemMenuGestureTap: CardsArea needs the whole shell.
        function initTestCase() {
            var xhr = new XMLHttpRequest();
            xhr.open("GET", Qt.resolvedUrl("../qml/CardsArea.qml"), false);
            xhr.send();
            var found = /\n    function backHandler\(modifiers\) \{\n[\s\S]*?\n    \}\n/.exec(xhr.responseText);
            verify(found, "no backHandler in CardsArea.qml");
            cardsArea = Qt.createQmlObject("import QtQuick 2.0\nQtObject {" + found[0] + "}", root);
            overlaysManagerInstance.appendKeyboardWindow(panelWindow);
        }

        function init() {
            failOnWarning(/TypeError|ReferenceError/);
            cardBacks = 0;
            inputMethodStandIn.deactivated = 0;
            compositorStandIn.closed = [];
        }

        function cleanup() {
            overlaysManagerInstance.visible = true;
            statusBarInstance.systemMenuVisible = false;
            panelWindow.surface.hasContent = false;
            popupWindow.surface.hasContent = false;
            inputMethodStandIn.panelRect = Qt.rect(0, 0, 0, 0);
        }

        function showPanel(panelHeight) {
            inputMethodStandIn.panelRect = Qt.rect(0, overlaysManagerInstance.height - panelHeight,
                                                   root.width, panelHeight);
            panelWindow.surface.hasContent = true;
        }

        function swipeBack() {
            var x = gestureArea.width / 2, y = gestureArea.height / 2;
            mousePress(gestureArea, x, y);
            for (var i = 1; i <= 5; i++)
                mouseMove(gestureArea, x - 40 * i, y, 5);
            mouseRelease(gestureArea, x - 200, y);
        }

        function test_no_keyboard() {
            swipeBack();
            compare(cardBacks, 1);
            compare(inputMethodStandIn.deactivated, 0);
        }

        function test_keyboard_first_then_the_card() {
            showPanel(Units.gu(24));
            swipeBack();
            compare(inputMethodStandIn.deactivated, 1);
            compare(cardBacks, 0, "back reached the card too");
            swipeBack();
            compare(inputMethodStandIn.deactivated, 1);
            compare(cardBacks, 1, "the next back did not reach the card");
        }

        // The suggestion bar alone, under a physical keyboard
        function test_suggestion_bar_is_not_a_keyboard() {
            showPanel(Units.gu(5.5));
            swipeBack();
            compare(inputMethodStandIn.deactivated, 0);
            compare(cardBacks, 1);
        }

        function test_popup_first_then_the_keyboard() {
            showPanel(Units.gu(24));
            overlaysManagerInstance.appendKeyboardWindow(popupWindow);
            popupWindow.surface.hasContent = true;
            swipeBack();
            compare(compositorStandIn.closed.length, 1);
            compare(inputMethodStandIn.deactivated, 0);
            compare(cardBacks, 0);
            swipeBack();
            compare(inputMethodStandIn.deactivated, 1);
            compare(cardBacks, 0);
        }

        function test_system_menu_before_the_keyboard() {
            showPanel(Units.gu(24));
            statusBarInstance.systemMenuVisible = true;
            swipeBack();
            compare(statusBarInstance.systemMenuVisible, false);
            compare(inputMethodStandIn.deactivated, 0);
            compare(cardBacks, 0);
        }

        function test_hidden_overlay_does_not_take_back() {
            showPanel(Units.gu(24));
            overlaysManagerInstance.visible = false;
            swipeBack();
            compare(inputMethodStandIn.deactivated, 0);
            compare(cardBacks, 1);
        }
    }
}
