import QtQuick 2.0
import QtTest 1.0

import "../qml/Connectors"

/*
 * Which physical keys count as typing, which takes the edit pill away. Keys are
 * fed to _onKey(), the function KeyboardActivity registers with the
 * compositor's key filter.
 */
TestCase {
    name: "KeyboardActivity"

    // What the shell has by this name: none here, the keys are fed by hand
    property var compositor: null

    KeyboardActivity { id: activity }

    SignalSpy {
        id: typedSpy
        target: activity
        signalName: "typed"
    }

    function init() {
        typedSpy.clear();
        activity.arrowKeysWanted = true;
    }

    // A phone without a keyboard gets arrows from its fingerprint sensor, which
    // nobody typed: a finger resting on it must not take the pill away
    function test_arrows_without_a_keyboard_data() {
        return [
            { tag: "up", key: Qt.Key_Up, types: 0 },
            { tag: "down", key: Qt.Key_Down, types: 0 },
            { tag: "left", key: Qt.Key_Left, types: 0 },
            { tag: "right", key: Qt.Key_Right, types: 0 },
            { tag: "letter", key: Qt.Key_A, types: 1 },
            { tag: "backspace", key: Qt.Key_Backspace, types: 1 }
        ];
    }
    function test_arrows_without_a_keyboard(data) {
        activity.arrowKeysWanted = false;
        compare(activity._onKey(data.key, true, false, 0), activity.nextPolicy);
        compare(typedSpy.count, data.types);
    }

    function test_typing_data() {
        return [
            { tag: "letter", key: Qt.Key_A, types: 1 },
            { tag: "space", key: Qt.Key_Space, types: 1 },
            { tag: "letter with an accent", key: Qt.Key_Eacute, types: 1 },
            { tag: "backspace", key: Qt.Key_Backspace, types: 1 },
            { tag: "return", key: Qt.Key_Return, types: 1 },
            { tag: "left", key: Qt.Key_Left, types: 1 },
            { tag: "up", key: Qt.Key_Up, types: 1 },
            { tag: "shift", key: Qt.Key_Shift, types: 0 },
            { tag: "alt", key: Qt.Key_Alt, types: 0 },
            { tag: "control", key: Qt.Key_Control, types: 0 },
            { tag: "volume up", key: Qt.Key_VolumeUp, types: 0 },
            { tag: "power", key: Qt.Key_PowerOff, types: 0 },
            { tag: "back", key: Qt.Key_Back, types: 0 },
            { tag: "unknown", key: Qt.Key_unknown, types: 0 }
        ];
    }

    function test_typing(data) {
        compare(activity._onKey(data.key, true, false, 0), activity.nextPolicy,
                "only watched, never taken");
        compare(typedSpy.count, data.types);
        compare(activity._onKey(data.key, true, true, 0), activity.nextPolicy);
        compare(activity._onKey(data.key, false, false, 0), activity.nextPolicy);
        compare(typedSpy.count, data.types, "not again for a repeat or the release");
    }
}
