import QtQuick 2.15

// What PasswordKeyboard.qml's InputMethodBridge has, for tst_LockPasswordKeyboard
QtObject {
    property var inputMethod: null
    property Item field: null
    property bool active: false
    property int updates: 0
    property int starts: 0
    onActiveChanged: if (active) ++starts
    function update() { ++updates; }
}
