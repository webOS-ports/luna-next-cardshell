import QtQuick 2.15
import QtTest 1.0

import "../qml/LockScreen"

/*
 * The password is typed on the on-screen keyboard, which the shell's own
 * fields have to ask for: without it a phone that has no other keyboard
 * could not be unlocked. And the dialog stays clear of the keys.
 */
Item {
    id: root
    width: 480
    height: 800

    QtObject { id: method }
    PinPasswordLock { id: pad; visible: false }
    Item {
        id: windows
        function switchToLockscreen() {}
        function switchToCardView() {}
    }
    LockScreen { id: lockScreen; anchors.fill: parent; visible: false; windowManagerInstance: windows }
    SignalSpy { id: submitted; target: pad; signalName: "passwordSubmitted" }

    function find(item, test) {
        for (var i = 0; i < item.children.length; ++i) {
            var found = test(item.children[i]) ? item.children[i] : find(item.children[i], test);
            if (found)
                return found;
        }
        return null;
    }

    TestCase {
        name: "LockPasswordKeyboard"
        when: windowShown

        property Item field: null
        property var keyboard: null

        function init() {
            field = find(pad, function (i) { return i.keyboardSource !== undefined; });
            verify(field);
            field.keyboardSource = Qt.resolvedUrl("FakePasswordKeyboard.qml");
            pad.inputMethod = method;
            pad.isPINEntry = false;
            pad.visible = true;
            keyboard = find(field, function (i) { return i.sourceComponent !== undefined; }).item;
            submitted.clear();
        }

        function cleanup() {
            pad.lockoutLeft = 0;
            pad.visible = false;
            pad.submitting = false;
        }

        function input() {
            return find(field, function (i) { return i.echoMode !== undefined; });
        }

        function test_it_is_there_while_the_password_is_asked_for() {
            verify(keyboard);
            compare(keyboard.inputMethod, method);
            compare(keyboard.field, input());
            verify(keyboard.active);
            pad.visible = false;
            verify(!keyboard.active);
            pad.visible = true;
            verify(keyboard.active);
        }

        function test_not_for_a_pin() {
            pad.isPINEntry = true;
            compare(find(field, function (i) { return i.sourceComponent !== undefined; }).item, null);
        }

        function test_not_while_locked_out() {
            pad.startLockout(30);
            verify(!keyboard.active);
            pad.lockoutLeft = 0;
            verify(keyboard.active);
        }

        function test_a_tap_brings_it_back() {
            keyboard.active = false; // the input method went to another field
            mouseClick(input());
            verify(keyboard.active);
        }

        function test_it_is_told_what_is_in_the_field() {
            var before = keyboard.updates;
            input().insert(0, "a");
            verify(keyboard.updates > before);
        }

        function test_enter_sends_the_password() {
            input().insert(0, "secret");
            input().accepted();
            compare(submitted.count, 1);
            compare(submitted.signalArguments[0][0], "secret");
            pad.handlePasscodeResult({ payload: JSON.stringify({ returnValue: false }) });
            verify(!pad.submitting);
            compare(field.enteredText, "");
        }

        function hasTitle(text) {
            return find(pad, function (i) { return i.text === text; }) !== null;
        }

        function test_typing_takes_the_error_away() {
            pad.handlePasscodeResult({ payload: JSON.stringify({ returnValue: false }) });
            verify(hasTitle("Password incorrect"));
            input().insert(0, "a");
            verify(hasTitle("Device Locked"));
        }

        function test_the_dialog_is_clear_of_the_keys() {
            lockScreen.visible = true;
            lockScreen.deviceLockMode = "password";
            lockScreen.state = "pin-password";
            var dialog = find(lockScreen, function (i) { return i.minPassLength !== undefined; });
            fuzzyCompare(dialog.y + dialog.height / 2, lockScreen.height / 2, 1);
            lockScreen.keyboardTop = 420;
            verify(dialog.y >= 0);
            verify(dialog.y + dialog.height <= 420, "it ends at " + (dialog.y + dialog.height));
            lockScreen.keyboardTop = 0;
            fuzzyCompare(dialog.y + dialog.height / 2, lockScreen.height / 2, 1);
            lockScreen.state = "none";
            lockScreen.visible = false;
        }
    }
}
