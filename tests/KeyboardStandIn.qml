import QtQuick 2.0
import LunaNext.Common 0.1

/*
 * The compositor's input method, the keyboard and com.webos.service.ime, for
 * tests of what the shell does with them. They answer as the real ones do:
 *
 *  - deactivate() and hidePanel() do nothing without a field that has the
 *    input (WaylandInputMethod: no active context), and the keys stay;
 *  - ending a field's input tells its application, which may ask again;
 *  - hiding unmaps the panel window and leaves its last rectangle behind;
 *  - beside a physical keyboard that can be typed on, only the suggestion bar
 *    is up, unless the keys are forced;
 *  - setOnScreenKeyboardForced() is a call that may not be answered.
 *
 * An application is a KeyboardClient. Keys for a field the compositor knows
 * nothing of, the shell's own, come with showKeysWithoutField().
 */
Item {
    id: standIn

    //! The KeyboardOverlay under test: the panel is laid out in it
    property Item overlay: null

    //! luna-surfacemanager with hidePanel(), webOS-ports/luna-surfacemanager#40
    property bool canHidePanel: false
    //! Whether com.webos.service.ime answers. If not, nothing changes.
    property bool imeAnswers: true

    readonly property real keysHeight: Units.gu(24)
    readonly property real barHeight: Units.gu(5.5)

    property alias inputMethod: inputMethodObject
    property alias compositor: compositorObject
    property alias keyboardStatus: keyboardStatusObject
    property alias panelWindow: panelWindowItem
    property alias popupWindow: popupWindowItem

    //! The KeyboardClient whose field has the input, if any
    property Item field: null
    //! Whether the panel has been asked for and not hidden since
    property bool panelWanted: false
    property bool keysWithoutField: false

    //! Every call the shell made that changed something, in order
    property var calls: []
    function count(name) {
        return calls.filter(function (c) { return c === name; }).length;
    }

    QtObject {
        id: inputMethodObject
        property rect panelRect: Qt.rect(0, 0, 0, 0)
        property bool active: false
        property Item targetSurfaceItem: null
        property var hidePanel: standIn.canHidePanel ? standIn._hidePanel : null

        function deactivate() {
            if (!active)
                return;
            standIn.calls = standIn.calls.concat(["deactivate"]);
            var left = standIn.field;
            standIn._endInput();
            if (left)
                left.inputEnded();
        }
    }

    function _hidePanel() {
        if (!inputMethodObject.active)
            return;
        calls = calls.concat(["hidePanel"]);
        panelWanted = false;
        _layOut();
    }

    function _endInput() {
        field = null;
        panelWanted = false;
        inputMethodObject.active = false;
        _layOut();
    }

    QtObject {
        id: compositorObject
        property ListModel surfaceModel: ListModel {}
        property QtObject inputMethod: inputMethodObject
        property var closed: []
        function closeWindow(window) {
            closed = closed.concat([window]);
            window.surface.hasContent = false;
        }
    }

    QtObject {
        id: keyboardStatusObject
        property bool hardwareKeyboardPresent: false
        //! As maliit reports it: forcing the keys has it take every physical
        //! keyboard for not usable, whether it could be typed on or not.
        property bool hardwareKeyboardUsable: canBeTypedOn && !onScreenKeyboardForced
        property bool canBeTypedOn: false
        property bool onScreenKeyboardForced: false
        function setOnScreenKeyboardForced(forced) {
            standIn.calls = standIn.calls.concat(["setOnScreenKeyboardForced"]);
            if (!standIn.imeAnswers)
                return;
            // In the order KeyboardService sets them
            hardwareKeyboardUsable = canBeTypedOn && !forced;
            onScreenKeyboardForced = forced;
            standIn._layOut();
        }
        onHardwareKeyboardUsableChanged: standIn._layOut()
    }

    component KeyboardWindow: Item {
        property bool isPopup: false
        property QtObject surface: QtObject { property bool hasContent: false }
        function changeSize(size) {}
    }
    KeyboardWindow { id: panelWindowItem }
    KeyboardWindow { id: popupWindowItem; isPopup: true }

    function _layOut() {
        var up = (panelWanted && inputMethodObject.active) || keysWithoutField;
        if (!up) {
            // The last rectangle stays behind
            panelWindowItem.surface.hasContent = false;
            return;
        }
        var keys = !keyboardStatusObject.hardwareKeyboardUsable
                   || keyboardStatusObject.onScreenKeyboardForced;
        var height = keys ? keysHeight : barHeight;
        inputMethodObject.panelRect = Qt.rect(0, overlay.height - height, overlay.width, height);
        panelWindowItem.surface.hasContent = true;
    }

    // What an application does, by way of its KeyboardClient

    //! A field gets the input: text_model activate and show_input_panel
    function activate(client) {
        if (field && field !== client)
            _endInput();
        inputMethodObject.targetSurfaceItem = client;
        field = client;
        panelWanted = true;
        inputMethodObject.active = true;
        _layOut();
    }

    //! show_input_panel alone, from a field that has the input already
    function showPanel(client) {
        if (field !== client)
            return;
        panelWanted = true;
        _layOut();
    }

    //! Its window lost the focus: the input is suspended, the target stays
    function suspend(client) {
        if (field === client)
            _endInput();
    }

    //! Keys for a field the compositor has no input for. The target is whatever
    //! application had it last.
    function showKeysWithoutField() {
        keysWithoutField = true;
        _layOut();
    }

    function showPopup() {
        overlay.appendKeyboardWindow(popupWindowItem);
        popupWindowItem.surface.hasContent = true;
    }

    Component.onCompleted: if (overlay) overlay.appendKeyboardWindow(panelWindowItem)
}
