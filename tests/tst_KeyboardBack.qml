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
        property bool active: false
        property Item targetSurfaceItem: null
        // As the input method answers it: the panel window is unmapped, and the
        // last rectangle stays behind.
        function deactivate() {
            deactivated++;
            active = false;
            panelWindow.surface.hasContent = false;
        }
        // Not there on a compositor that cannot take away the keys alone
        property var hidePanel: null
        property int hidden: 0
    }

    QtObject {
        id: compositorStandIn
        property ListModel surfaceModel: ListModel {}
        property QtObject inputMethod: inputMethodStandIn
        property var closed: []
        function closeWindow(window) { closed = closed.concat([window]); }
    }

    // KeyboardService, on a device with no physical keyboard until a test says so
    QtObject {
        id: keyboardStatusStandIn
        property bool hardwareKeyboardPresent: false
        property bool onScreenKeyboardForced: false
        // The keys go and the suggestion bar stays
        function setOnScreenKeyboardForced(forced) {
            onScreenKeyboardForced = forced;
            testCase.showPanel(Units.gu(forced ? 24 : 5.5));
        }
    }

    property Item overlaysManagerInstance: KeyboardOverlay {
        keyboardStatus: keyboardStatusStandIn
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

    // Two applications' windows
    Item { id: appWindow }
    Item { id: otherWindow }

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
            inputMethodStandIn.active = false;
            inputMethodStandIn.targetSurfaceItem = null;
            inputMethodStandIn.deactivated = 0;
            inputMethodStandIn.hidePanel = null;
            inputMethodStandIn.hidden = 0;
            keyboardStatusStandIn.hardwareKeyboardPresent = false;
            keyboardStatusStandIn.onScreenKeyboardForced = false;
            overlaysManagerInstance.dismissedOn = null;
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

        // The Sym page of a physical keyboard, or its on-screen keyboard turned
        // on: the keys go, and the field can still be typed in.
        function test_physical_keyboard_keeps_its_input() {
            keyboardStatusStandIn.hardwareKeyboardPresent = true;
            appWindow.forceActiveFocus();
            requestKeyboard(appWindow);
            keyboardStatusStandIn.onScreenKeyboardForced = true;
            swipeBack();
            compare(keyboardStatusStandIn.onScreenKeyboardForced, false);
            compare(inputMethodStandIn.deactivated, 0);
            verify(inputMethodStandIn.active, "the field lost its input");
            compare(cardBacks, 0, "back reached the card too");

            // Nor does it lose it by the card being left and opened again
            otherWindow.forceActiveFocus();
            inputMethodStandIn.active = false;
            appWindow.forceActiveFocus();
            inputMethodStandIn.active = true;
            wait(50);
            verify(inputMethodStandIn.active, "the field did not get its input back");

            swipeBack();
            compare(cardBacks, 1, "the next back did not reach the card");
        }

        // A slider that is closed: the on-screen keyboard is the only one
        function test_physical_keyboard_not_in_use() {
            keyboardStatusStandIn.hardwareKeyboardPresent = true;
            showPanel(Units.gu(24));
            swipeBack();
            compare(inputMethodStandIn.deactivated, 1);
            compare(cardBacks, 0);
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

        // An application's text field asking for the keyboard
        function requestKeyboard(window) {
            inputMethodStandIn.targetSurfaceItem = window;
            inputMethodStandIn.active = true;
            showPanel(Units.gu(24));
        }

        // The keyboard closed on appWindow, which then loses the focus
        function dismissAndLeave() {
            appWindow.forceActiveFocus();
            requestKeyboard(appWindow);
            swipeBack();
            verify(!inputMethodStandIn.active);
            otherWindow.forceActiveFocus();
        }

        function test_stays_closed_when_the_card_is_opened_again() {
            dismissAndLeave();
            // Every time, not only the first
            for (var i = 0; i < 2; i++) {
                appWindow.forceActiveFocus();
                requestKeyboard(appWindow);
                tryCompare(inputMethodStandIn, "active", false);
                compare(inputMethodStandIn.deactivated, 2 + i);
                otherWindow.forceActiveFocus();
            }
        }

        function test_tapping_the_field_brings_it_back() {
            dismissAndLeave();
            appWindow.forceActiveFocus();
            wait(500);
            requestKeyboard(appWindow);
            wait(50);
            verify(inputMethodStandIn.active, "a tapped field got no keyboard");
            // And from then on it is as if it had never been closed
            otherWindow.forceActiveFocus();
            inputMethodStandIn.active = false;
            appWindow.forceActiveFocus();
            requestKeyboard(appWindow);
            wait(50);
            verify(inputMethodStandIn.active);
        }

        function test_tapping_the_field_without_leaving() {
            appWindow.forceActiveFocus();
            requestKeyboard(appWindow);
            swipeBack();
            requestKeyboard(appWindow);
            wait(50);
            verify(inputMethodStandIn.active, "a tapped field got no keyboard");
        }

        function canHideKeys() {
            inputMethodStandIn.hidePanel = function () {
                inputMethodStandIn.hidden++;
                panelWindow.surface.hasContent = false;
            };
        }

        function test_the_field_keeps_its_input() {
            canHideKeys();
            appWindow.forceActiveFocus();
            requestKeyboard(appWindow);
            swipeBack();
            compare(inputMethodStandIn.hidden, 1);
            compare(inputMethodStandIn.deactivated, 0);
            verify(inputMethodStandIn.active, "it can still be pasted into");
            compare(cardBacks, 0);
            swipeBack();
            compare(cardBacks, 1, "the next back did not reach the card");
        }

        function test_keys_alone_stay_away_when_the_card_is_opened_again() {
            canHideKeys();
            appWindow.forceActiveFocus();
            requestKeyboard(appWindow);
            swipeBack();
            for (var i = 0; i < 2; i++) {
                otherWindow.forceActiveFocus();
                inputMethodStandIn.active = false;
                appWindow.forceActiveFocus();
                requestKeyboard(appWindow);
                tryCompare(inputMethodStandIn, "hidden", 2 + i);
                verify(inputMethodStandIn.active);
            }
            // The field tapped: only the keys come, it had its input all along
            wait(500);
            showPanel(Units.gu(24));
            compare(overlaysManagerInstance.dismissedOn, null);
            otherWindow.forceActiveFocus();
            inputMethodStandIn.active = false;
            appWindow.forceActiveFocus();
            requestKeyboard(appWindow);
            wait(50);
            compare(inputMethodStandIn.hidden, 3, "closed again after a tap");
        }

        // A field of another window, the shell's search among them, has no say
        // in what was closed here
        function test_another_window_does_not_end_it() {
            dismissAndLeave();
            requestKeyboard(otherWindow);
            inputMethodStandIn.active = false;
            appWindow.forceActiveFocus();
            requestKeyboard(appWindow);
            tryCompare(inputMethodStandIn, "active", false);
        }

        function test_another_application_gets_its_keyboard() {
            dismissAndLeave();
            requestKeyboard(otherWindow);
            wait(50);
            verify(inputMethodStandIn.active);
        }

        // Left with the keyboard up, it comes back with it, as before
        function test_not_dismissed_comes_back() {
            appWindow.forceActiveFocus();
            requestKeyboard(appWindow);
            otherWindow.forceActiveFocus();
            inputMethodStandIn.active = false;
            appWindow.forceActiveFocus();
            requestKeyboard(appWindow);
            wait(50);
            verify(inputMethodStandIn.active);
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
