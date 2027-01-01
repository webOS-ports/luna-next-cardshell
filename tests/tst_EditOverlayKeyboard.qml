import QtQuick 2.0
import QtTest 1.0

import "../qml"
import "../qml/WindowManager"

/*
 * The edit pill and the on-screen keyboard. The keyboard is drawn under the
 * pill, so the pill must never come up on it, never hang over it, and never
 * take a key press for itself.
 */
Item {
    id: root

    width: 480
    height: 800

    QtObject {
        id: keyboard
        property bool inputFocus: true
        property bool inputHasSelection: false
        property bool inputSelectionKnown: true
        property bool inputHasText: true
        property var spellingSuggestions: []
        property bool spellingCanLearn: false
        property string spellingWord: ""
        property var spellingRect: null
    }

    // What the compositor offers: the input method's panel rectangle, in the
    // panel window's coordinates.
    QtObject {
        id: inputMethod
        property rect panelRect: Qt.rect(0, 0, 0, 0)
        property bool active: true
        property int hidden: 0
        function hidePanel() { hidden++; }
    }

    QtObject {
        id: compositor
        property ListModel surfaceModel: ListModel {}
        property QtObject inputMethod: inputMethod
    }

    // Stands in for the application: what a press reaches when nothing above
    // it takes it.
    MouseArea {
        id: below
        anchors.fill: parent
        property int presses: 0
        onPressed: below.presses++
    }

    // Laid out as in CardsArea: under the status bar.
    KeyboardOverlay {
        id: keyboardOverlay
        y: 30
        width: parent.width
        height: parent.height - 30
        compositorInstance: compositor
        keyboardStatus: hardware
    }

    QtObject {
        id: hardware
        property bool hardwareKeyboardPresent: false
        property bool hardwareKeyboardUsable: false
        property bool onScreenKeyboardForced: false
    }

    // The keyboard's own window: screen-sized, keys drawn in a strip of it.
    Item {
        id: panelWindow
        property bool isPopup: false
        property QtObject surface: QtObject {
            property bool hasContent: false
        }
        function changeSize(size) {}
    }

    EditOverlay {
        id: overlay
        anchors.fill: parent
        keyboardService: keyboard
        keyboardRect: Qt.rect(keyboardOverlay.x + keyboardOverlay.keyboardRect.x,
                              keyboardOverlay.y + keyboardOverlay.keyboardRect.y,
                              keyboardOverlay.keyboardRect.width,
                              keyboardOverlay.keyboardRect.height)
    }

    TestCase {
        name: "EditOverlayKeyboard"
        when: windowShown

        // The keys: a 300 px strip at the bottom of the panel window, which is
        // screen y 470..770.
        readonly property rect keys: Qt.rect(0, 440, 480, 300)

        function initTestCase() {
            keyboardOverlay.appendKeyboardWindow(panelWindow);
        }

        function showKeyboard() {
            inputMethod.panelRect = keys;
            panelWindow.surface.hasContent = true;
        }

        function cleanup() {
            overlay.hide();
            inputMethod.panelRect = Qt.rect(0, 0, 0, 0);
            panelWindow.surface.hasContent = false;
            below.presses = 0;
            keyboardOverlay.fingerDown = false;
            keyboardOverlay.letKeysUp();
            hardware.hardwareKeyboardPresent = false;
            hardware.hardwareKeyboardUsable = false;
            hardware.onScreenKeyboardForced = false;
            inputMethod.hidden = 0;
        }

        // An application asks for the keys on the hold that raised the pill
        function test_keys_stay_down_through_a_hold() {
            keyboardOverlay.keepKeysDown();
            compare(inputMethod.hidden, 1);
            overlay.showAt(240, 600);
            verify(overlay.visible);
            showKeyboard();
            compare(inputMethod.hidden, 2, "sent away again");
            compare(keyboardOverlay.keyboardRect.height, 0);
            compare(keyboardOverlay.opacity, 0);
            verify(overlay.visible, "the pill is not taken along");

            // The next press may be for the keys
            keyboardOverlay.letKeysUp();
            compare(keyboardOverlay.keyboardRect.height, keys.height);
            compare(keyboardOverlay.opacity, 1);
        }

        function test_keys_are_not_kept_down_for_long() {
            keyboardOverlay.keepKeysDown();
            tryCompare(keyboardOverlay, "opacity", 1, 2000);
            showKeyboard();
            compare(inputMethod.hidden, 1);
            compare(keyboardOverlay.keyboardRect.height, keys.height);
        }

        // Its suggestion bar and its typing are the input method's
        function test_a_physical_keyboard_is_left_alone() {
            hardware.hardwareKeyboardPresent = true;
            hardware.hardwareKeyboardUsable = true;
            keyboardOverlay.keepKeysDown();
            showKeyboard();
            compare(inputMethod.hidden, 0);
            compare(keyboardOverlay.opacity, 1);
        }

        // The keys are on screen all the same: a slider that is closed, or the
        // on-screen keyboard asked for beside the physical one
        function test_a_physical_keyboard_with_the_keys_on_screen_data() {
            return [{ tag: "closed slider", usable: false, forced: false },
                    { tag: "on-screen keyboard forced", usable: true, forced: true }];
        }
        function test_a_physical_keyboard_with_the_keys_on_screen(data) {
            hardware.hardwareKeyboardPresent = true;
            hardware.hardwareKeyboardUsable = data.usable;
            hardware.onScreenKeyboardForced = data.forced;
            keyboardOverlay.keepKeysDown();
            compare(inputMethod.hidden, 1);
            showKeyboard();
            compare(inputMethod.hidden, 2);
            compare(keyboardOverlay.opacity, 0);
        }

        // The finger that holds may stay down for long, and the application
        // asks for the keys when it lifts: a moment from then, not from the hold
        function test_keys_stay_down_until_the_finger_lifts() {
            keyboardOverlay.fingerDown = true;
            keyboardOverlay.keepKeysDown();
            wait(1800);
            showKeyboard();
            compare(inputMethod.hidden, 2, "sent away while the finger is down");
            compare(keyboardOverlay.keyboardRect.height, 0);
            panelWindow.surface.hasContent = false;

            keyboardOverlay.fingerDown = false;
            wait(600);
            showKeyboard();
            compare(inputMethod.hidden, 3, "and as it lifts");
            compare(keyboardOverlay.opacity, 0);
            panelWindow.surface.hasContent = false;

            tryCompare(keyboardOverlay, "opacity", 1, 1000);
            showKeyboard();
            compare(inputMethod.hidden, 3, "not for long after");
            compare(keyboardOverlay.keyboardRect.height, keys.height);
        }

        // A tap on the field right after the hold is for the keys
        function test_the_next_press_gets_the_keys() {
            keyboardOverlay.fingerDown = true;
            keyboardOverlay.keepKeysDown();
            keyboardOverlay.fingerDown = false;
            keyboardOverlay.fingerDown = true;
            keyboardOverlay.fingerDown = false;
            showKeyboard();
            compare(inputMethod.hidden, 1);
            compare(keyboardOverlay.keyboardRect.height, keys.height);
            compare(keyboardOverlay.opacity, 1);
        }

        // A finger that is never seen to lift
        function test_keys_are_not_kept_down_for_good() {
            keyboardOverlay.fingerDown = true;
            keyboardOverlay.keepKeysDown();
            tryCompare(keyboardOverlay, "opacity", 1, 11000);
            showKeyboard();
            compare(keyboardOverlay.keyboardRect.height, keys.height);
        }

        function test_no_keyboard_no_rect() {
            compare(keyboardOverlay.keyboardRect.height, 0);
        }

        function test_rect_while_shown() {
            showKeyboard();
            compare(overlay.keyboardRect, Qt.rect(0, 470, 480, 300));
        }

        // Hiding unmaps the window and leaves the last rectangle behind.
        function test_stale_rect_once_hidden() {
            showKeyboard();
            panelWindow.surface.hasContent = false;
            compare(keyboardOverlay.keyboardRect.height, 0);
        }

        // The keyboard with nothing to show masks itself to a single pixel.
        function test_one_pixel_mask_is_no_keyboard() {
            showKeyboard();
            inputMethod.panelRect = Qt.rect(0, 709, 1, 1);
            compare(keyboardOverlay.keyboardRect.height, 0);
        }

        function test_never_shown_on_the_keys() {
            showKeyboard();
            overlay.showAt(240, 600);
            verify(!overlay.visible);
        }

        function test_shown_on_the_same_spot_without_a_keyboard() {
            overlay.showAt(240, 600);
            verify(overlay.visible);
        }

        function test_hangs_above_the_keys_not_over_them() {
            showKeyboard();
            overlay.showAt(240, 450);
            verify(overlay.visible);

            var pill = findChild(overlay, "editPill");
            verify(pill !== null);
            verify(!pill.below);
            verify(pill.y + pill.height <= 470);
        }

        function test_keyboard_coming_up_moves_the_pill_above_it() {
            overlay.showAt(240, 450);
            var pill = findChild(overlay, "editPill");
            verify(pill.below);

            showKeyboard();
            verify(overlay.visible);
            verify(!pill.below);
            verify(pill.y + pill.height <= 470);
        }

        function test_keyboard_coming_up_over_the_text_hides_the_pill() {
            overlay.showAt(240, 600);
            verify(overlay.visible);
            showKeyboard();
            verify(!overlay.visible);
        }

        // The press that takes the pill away is a key press as well.
        function test_key_press_dismisses_and_reaches_the_keys() {
            showKeyboard();
            overlay.showAt(240, 200);
            verify(overlay.visible);

            mousePress(root, 240, 600);
            mouseRelease(root, 240, 600);
            verify(!overlay.visible);
            compare(below.presses, 1);
        }

        // Elsewhere too: a tap into the text, to put the caret there, is not
        // spent on taking the pill away.
        function test_press_elsewhere_dismisses_and_goes_through() {
            showKeyboard();
            overlay.showAt(240, 200);
            verify(overlay.visible);

            mousePress(root, 240, 400);
            mouseRelease(root, 240, 400);
            verify(!overlay.visible);
            compare(below.presses, 1);
        }
    }
}
