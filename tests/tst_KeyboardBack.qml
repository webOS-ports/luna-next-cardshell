import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1

import "../qml/WindowManager"

/*
 * Back with the on-screen keyboard up closes the keyboard and does only that;
 * the next back reaches the card. With no keyboard, back is back.
 *
 * The real KeyboardOverlay and LunaGestureArea, and CardsArea's own backHandler,
 * against a compositor, keyboard and applications that answer as the real ones
 * do: KeyboardStandIn and KeyboardClient. Each test has a set of its own.
 */
Item {
    id: root
    width: 480
    height: 800

    component Rig: Item {
        id: rig
        anchors.fill: parent
        property alias overlay: overlay
        property alias keyboard: keyboard
        property alias app: app
        property alias other: other
        property alias chat: chat
        property alias justType: justType

        KeyboardOverlay {
            id: overlay
            width: root.width
            height: root.height - gestureArea.height
            compositorInstance: keyboard.compositor
            keyboardStatus: keyboard.keyboardStatus
        }
        KeyboardStandIn { id: keyboard; overlay: overlay }

        KeyboardClient { id: app; keyboard: keyboard; type: "_WEBOS_WINDOW_TYPE_CARD" }
        KeyboardClient { id: other; keyboard: keyboard; type: "_WEBOS_WINDOW_TYPE_CARD" }
        KeyboardClient { id: chat; keyboard: keyboard; type: "_WEBOS_WINDOW_TYPE_CARD"; reactivates: true }
        KeyboardClient { id: justType; keyboard: keyboard; type: "_WEBOS_WINDOW_TYPE_SYSTEM_UI" }
        // Something else to have the focus: the card view, the launcher
        Item { id: elsewhere }
        function leave() { elsewhere.forceActiveFocus(); }
    }
    Component { id: rigComponent; Rig {} }
    Component { id: clientComponent; KeyboardClient { type: "_WEBOS_WINDOW_TYPE_CARD" } }

    property Item rig: null

    // CardsArea's names for what its backHandler talks to
    property Item overlaysManagerInstance: rig ? rig.overlay : null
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
        }

        function init() {
            failOnWarning(/TypeError|ReferenceError/);
            cardBacks = 0;
            statusBarInstance.systemMenuVisible = false;
            root.rig = createTemporaryObject(rigComponent, root);
            verify(root.rig);
        }

        function cleanup() {
            root.rig = null;
        }

        function swipeBack() {
            var x = gestureArea.width / 2, y = gestureArea.height / 2;
            mousePress(gestureArea, x, y);
            for (var i = 1; i <= 5; i++)
                mouseMove(gestureArea, x - 40 * i, y, 5);
            mouseRelease(gestureArea, x - 200, y);
        }

        //! A card opened and its field tapped: the keyboard is up
        function typeIn(client) {
            client.forceActiveFocus();
            client.tapField();
            verify(rig.overlay.keysShown, "no keyboard for a tapped field");
        }

        //! Past the time in which a request is taken to have come with the
        //! focus, or with the keyboard being closed
        function later() { wait(500); }

        function test_no_keyboard() {
            swipeBack();
            compare(cardBacks, 1);
            compare(rig.keyboard.calls.length, 0);
        }

        function test_keyboard_first_then_the_card() {
            typeIn(rig.app);
            swipeBack();
            compare(rig.keyboard.count("deactivate"), 1);
            verify(!rig.overlay.keysShown);
            compare(cardBacks, 0, "back reached the card too");
            swipeBack();
            compare(rig.keyboard.count("deactivate"), 1);
            compare(cardBacks, 1, "the next back did not reach the card");
        }

        // The suggestion bar alone, under a physical keyboard
        function test_suggestion_bar_is_not_a_keyboard() {
            rig.keyboard.keyboardStatus.hardwareKeyboardPresent = true;
            rig.keyboard.keyboardStatus.canBeTypedOn = true;
            rig.app.forceActiveFocus();
            rig.app.tapField();
            compare(rig.overlay.keyboardRect.height, rig.keyboard.barHeight);
            swipeBack();
            compare(rig.keyboard.calls.length, 0);
            compare(cardBacks, 1);
        }

        // The Sym page of a physical keyboard, or its on-screen keyboard turned
        // on: the keys go, and the field can still be typed in.
        function test_physical_keyboard_keeps_its_input() {
            var status = rig.keyboard.keyboardStatus;
            status.hardwareKeyboardPresent = true;
            status.canBeTypedOn = true;
            status.onScreenKeyboardForced = true;
            typeIn(rig.app);
            swipeBack();
            compare(status.onScreenKeyboardForced, false);
            compare(rig.keyboard.count("deactivate"), 0);
            verify(rig.keyboard.inputMethod.active, "the field lost its input");
            compare(rig.overlay.keyboardRect.height, rig.keyboard.barHeight);
            compare(cardBacks, 0, "back reached the card too");

            // Nor does it lose it by the card being left and opened again
            rig.leave();
            rig.app.forceActiveFocus();
            wait(50);
            verify(rig.keyboard.inputMethod.active, "the field did not get its input back");

            swipeBack();
            compare(cardBacks, 1, "the next back did not reach the card");
        }

        // A slider that is closed: the on-screen keyboard is the only one
        function test_physical_keyboard_not_in_use() {
            rig.keyboard.keyboardStatus.hardwareKeyboardPresent = true;
            typeIn(rig.app);
            swipeBack();
            compare(rig.keyboard.count("deactivate"), 1);
            compare(cardBacks, 0);
        }

        // The same, with On-Screen Keyboard left on from when it was open. That
        // looks the same as one that is open until the setting is off, so it is
        // turned off, and the keys are closed as on any phone.
        function test_closed_slider_with_the_keys_forced() {
            var status = rig.keyboard.keyboardStatus;
            status.hardwareKeyboardPresent = true;
            status.onScreenKeyboardForced = true;
            rig.keyboard.canHidePanel = true;
            typeIn(rig.app);
            swipeBack();
            compare(rig.keyboard.count("setOnScreenKeyboardForced"), 1);
            compare(rig.keyboard.count("hidePanel"), 1);
            compare(rig.keyboard.count("deactivate"), 0, "the field lost its input");
            verify(!rig.overlay.keysShown, "back was taken and the keys stayed");
            compare(cardBacks, 0);
            swipeBack();
            compare(cardBacks, 1, "the next back did not reach the card");
        }

        // The input method does not answer: back is not taken for nothing twice
        function test_forced_keys_that_do_not_go() {
            var status = rig.keyboard.keyboardStatus;
            status.hardwareKeyboardPresent = true;
            status.canBeTypedOn = true;
            status.onScreenKeyboardForced = true;
            rig.keyboard.imeAnswers = false;
            typeIn(rig.app);
            swipeBack();
            compare(rig.keyboard.count("setOnScreenKeyboardForced"), 1);
            verify(rig.overlay.keysShown);
            swipeBack();
            compare(rig.keyboard.count("setOnScreenKeyboardForced"), 1, "asked again");
            verify(!rig.overlay.keysShown, "the second back did not close the keyboard either");
            swipeBack();
            compare(cardBacks, 1, "back never reached the card");
        }

        function test_popup_first_then_the_keyboard() {
            typeIn(rig.app);
            rig.keyboard.showPopup();
            swipeBack();
            compare(rig.keyboard.compositor.closed.length, 1);
            compare(rig.keyboard.count("deactivate"), 0);
            compare(cardBacks, 0);
            swipeBack();
            compare(rig.keyboard.count("deactivate"), 1);
            compare(cardBacks, 0);
        }

        function test_system_menu_before_the_keyboard() {
            typeIn(rig.app);
            statusBarInstance.systemMenuVisible = true;
            swipeBack();
            compare(statusBarInstance.systemMenuVisible, false);
            compare(rig.keyboard.calls.length, 0);
            compare(cardBacks, 0);
        }

        // Keys the compositor has no field for, one of the shell's own: there
        // is nothing to take them down with, so back is not held up by them,
        // and the application that had the input last is not marked for it.
        function test_keys_without_a_field_do_not_take_back() {
            typeIn(rig.app);
            rig.leave();
            verify(!rig.keyboard.inputMethod.active);
            compare(rig.keyboard.inputMethod.targetSurfaceItem, rig.app);
            rig.keyboard.showKeysWithoutField();
            verify(rig.overlay.keysShown);

            for (var i = 1; i <= 2; i++) {
                swipeBack();
                compare(cardBacks, i, "back stopped at keys it cannot close");
            }
            compare(rig.keyboard.calls.length, 0);

            rig.keyboard.keysWithoutField = false;
            rig.app.forceActiveFocus();
            wait(50);
            verify(rig.overlay.keysShown, "the application lost its keyboard for it");
        }

        // The keyboard closed on a client, which then loses the focus
        function dismissAndLeave(client) {
            typeIn(client);
            swipeBack();
            verify(!rig.overlay.keysShown);
            later();
            rig.leave();
        }

        function test_stays_closed_when_the_card_is_opened_again() {
            dismissAndLeave(rig.app);
            // Every time, not only the first
            for (var i = 0; i < 2; i++) {
                rig.app.forceActiveFocus();
                tryVerify(function () { return rig.keyboard.count("deactivate") === 2 + i; });
                wait(50);
                compare(rig.keyboard.count("deactivate"), 2 + i);
                verify(!rig.overlay.keysShown);
                rig.leave();
            }
        }

        // The application takes a while to ask, on a busy device
        function test_stays_closed_for_a_late_request() {
            rig.app.askDelay = 200;
            dismissAndLeave(rig.app);
            rig.app.forceActiveFocus();
            tryCompare(rig.keyboard, "calls", ["deactivate", "deactivate"]);
            verify(!rig.overlay.keysShown);
        }

        function test_tapping_the_field_brings_it_back() {
            dismissAndLeave(rig.app);
            rig.app.forceActiveFocus();
            later();
            rig.app.tapField();
            wait(50);
            verify(rig.overlay.keysShown, "a tapped field got no keyboard");
            // And from then on it is as if it had never been closed
            rig.leave();
            rig.app.forceActiveFocus();
            wait(50);
            verify(rig.overlay.keysShown);
        }

        function test_tapping_the_field_without_leaving() {
            typeIn(rig.app);
            swipeBack();
            later();
            rig.app.tapField();
            wait(50);
            verify(rig.overlay.keysShown, "a tapped field got no keyboard");
            // It is closed again like the first time
            swipeBack();
            verify(!rig.overlay.keysShown);
            compare(cardBacks, 0);
        }

        function test_the_field_keeps_its_input() {
            rig.keyboard.canHidePanel = true;
            typeIn(rig.app);
            swipeBack();
            compare(rig.keyboard.calls, ["hidePanel"]);
            verify(rig.keyboard.inputMethod.active, "it can still be pasted into");
            compare(cardBacks, 0);
            swipeBack();
            compare(cardBacks, 1, "the next back did not reach the card");
        }

        function test_keys_alone_stay_away_when_the_card_is_opened_again() {
            rig.keyboard.canHidePanel = true;
            dismissAndLeave(rig.app);
            for (var i = 0; i < 2; i++) {
                rig.app.forceActiveFocus();
                tryCompare(rig.keyboard.inputMethod, "active", true);
                tryCompare(rig.overlay, "keysShown", false);
                wait(50);
                verify(!rig.overlay.keysShown);
                verify(rig.keyboard.inputMethod.active);
                compare(rig.keyboard.count("deactivate"), 0);
                rig.leave();
            }
            // The field tapped: only the keys come, it had its input all along
            rig.app.forceActiveFocus();
            later();
            rig.app.tapField();
            verify(rig.overlay.keysShown);
            rig.leave();
            rig.app.forceActiveFocus();
            wait(50);
            verify(rig.overlay.keysShown, "closed again after a tap");
        }

        // A field of another window has no say in what was closed here
        function test_another_window_does_not_end_it() {
            dismissAndLeave(rig.app);
            typeIn(rig.other);
            rig.app.forceActiveFocus();
            tryVerify(function () { return rig.keyboard.count("deactivate") === 2; });
            verify(!rig.overlay.keysShown);
        }

        function test_another_application_gets_its_keyboard() {
            dismissAndLeave(rig.app);
            typeIn(rig.other);
            wait(50);
            verify(rig.overlay.keysShown);
        }

        // Closed in two applications: both stay closed, not only the last
        function test_two_applications_stay_closed() {
            dismissAndLeave(rig.app);
            dismissAndLeave(rig.other);
            for (var i = 0; i < 2; i++) {
                rig.app.forceActiveFocus();
                wait(50);
                verify(!rig.overlay.keysShown, "the first application has its keyboard back");
                rig.other.forceActiveFocus();
                wait(50);
                verify(!rig.overlay.keysShown, "the second application has its keyboard back");
            }
        }

        // Left with the keyboard up, it comes back with it, as before
        function test_not_dismissed_comes_back() {
            typeIn(rig.app);
            rig.leave();
            rig.app.forceActiveFocus();
            wait(50);
            verify(rig.overlay.keysShown);
        }

        // Just Type is given the focus every time it is opened. Its keyboard
        // closed with back the last time is no reason to open without one.
        function test_just_type_opens_with_its_keyboard() {
            dismissAndLeave(rig.justType);
            for (var i = 0; i < 2; i++) {
                rig.justType.forceActiveFocus();
                wait(50);
                verify(rig.overlay.keysShown, "Just Type opened without a keyboard");
                rig.leave();
            }
        }

        // The request of a returning application is turned down a moment
        // later. By then the input is another window's: its keyboard stays.
        function test_turning_down_leaves_another_window_alone() {
            dismissAndLeave(rig.app);
            // The moment its request is in, the other window has the input
            var taken = false;
            rig.keyboard.inputMethod.activeChanged.connect(function () {
                if (!taken && rig.keyboard.field === rig.app) {
                    taken = true;
                    rig.keyboard.activate(rig.other);
                }
            });
            rig.app.forceActiveFocus();
            tryVerify(function () { return taken; });
            wait(50);
            verify(rig.overlay.keysShown, "another window's keyboard was closed");
            compare(rig.keyboard.field, rig.other);
        }

        // An application that asks for its input again the moment it ends:
        // closing its keyboard does not last, so the next back is a back.
        function test_application_that_has_its_keyboard_straight_back() {
            typeIn(rig.chat);
            swipeBack();
            compare(cardBacks, 0);
            tryCompare(rig.overlay, "keysShown", true);
            swipeBack();
            compare(cardBacks, 1, "back never gets past the keyboard");
            compare(rig.keyboard.count("deactivate"), 1);

            // Until it has been away
            rig.leave();
            rig.chat.forceActiveFocus();
            wait(50);
            verify(rig.overlay.keysShown);
            later();
            swipeBack();
            compare(cardBacks, 1);
            compare(rig.keyboard.count("deactivate"), 2);
        }

        // The same on coming back to it: turned down once, not over and over
        function test_returning_application_that_asks_again() {
            dismissAndLeave(rig.app);
            rig.app.reactivates = true;
            rig.app.forceActiveFocus();
            tryCompare(rig.overlay, "keysShown", true);
            wait(100);
            compare(rig.keyboard.count("deactivate"), 2, "its input was ended again and again");
            swipeBack();
            compare(cardBacks, 1, "back never gets past the keyboard");
        }

        // A window that was closed is not kept for ever
        function test_closed_window_is_forgotten() {
            var client = createTemporaryObject(clientComponent, rig, { keyboard: rig.keyboard });
            dismissAndLeave(client);
            compare(rig.overlay.dismissed.length, 1);
            client.destroy();
            wait(50);
            dismissAndLeave(rig.app);
            compare(rig.overlay.dismissed.length, 1);
            compare(rig.overlay.dismissed[0], rig.app);
        }

        function test_hidden_overlay_does_not_take_back() {
            typeIn(rig.app);
            rig.overlay.visible = false;
            swipeBack();
            compare(rig.keyboard.calls.length, 0);
            compare(cardBacks, 1);
        }
    }
}
