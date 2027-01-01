import QtQuick 2.0

/*
 * An application's window with one text field in it, as the compositor and the
 * input method see it: see KeyboardStandIn.
 *
 * Give it the focus with forceActiveFocus(), as a card being opened gets it.
 */
Item {
    id: client

    property Item keyboard: null
    //! As WebOSSurfaceItem.type. Not there on what is not a surface.
    property var type: undefined

    //! Whether the application's own field is focused. It stays so while the
    //! window is away, and with the keyboard closed.
    property bool fieldFocused: false

    //! How long after its window got the focus it asks for the keyboard again.
    //! Some 10 ms on a Xperia X; never in the same breath.
    property int askDelay: 10
    //! Whether it asks for its input again as soon as it is told it has ended:
    //! a chat application that never lets go of its field.
    property bool reactivates: false
    property int inputEndedCount: 0

    //! The user taps the field
    function tapField() {
        fieldFocused = true;
        if (keyboard.field === client)
            keyboard.showPanel(client);
        else
            keyboard.activate(client);
    }

    //! The input method ended the field's input: text_model left
    function inputEnded() {
        inputEndedCount++;
        if (reactivates && activeFocus)
            Qt.callLater(function () { if (client.activeFocus) client.keyboard.activate(client); });
    }

    onActiveFocusChanged: {
        if (!activeFocus) {
            askTimer.stop();
            keyboard.suspend(client);
        } else if (fieldFocused) {
            askTimer.restart();
        }
    }

    Timer {
        id: askTimer
        interval: client.askDelay
        onTriggered: if (client.activeFocus) client.keyboard.activate(client)
    }
}
