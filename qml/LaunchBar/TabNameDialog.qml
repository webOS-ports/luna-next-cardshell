/*
 * Copyright (C) 2026 codepoet80 (LuneOS contributors)
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>
 */

import QtQuick 2.15

/*
 * webOS CE's Rename Tab / New Tab dialog (LunaCE renamedialog.cpp), over the
 * launcher: the launcher dimmed, a 520 x 150 panel centred and lifted 140 px
 * clear of the keyboard, the prompt above a box holding the name, up to 24
 * characters. A tab the user added gets a trash can beside the box, which
 * deletes it at once, with no confirmation, as LunaCE's does.
 *
 * The shell draws its own keyboard under it (ShellKeyboard: the system one
 * does not come up for the shell's own items); a hardware keyboard works too.
 *
 * Return or Done keeps the name. Tapping beside the panel keeps a new name for a tab
 * that has one, and throws a new tab away (keepOnTapAway false), as LunaCE
 * decided. Sizes are in TouchPad pixels, times tpx.
 */
Item {
    id: dialog

    property real tpx: 1
    property string prompt: ""
    property bool deletable: false
    property bool keepOnTapAway: true
    readonly property bool showing: visible
    readonly property string text: field.text
    // Its own, because visible also turns false when the launcher hides
    property bool __open: false
    //! What had the keyboard focus before the dialog
    property Item __focusBefore: null

    //! The name to keep (trimmed, never empty); not sent when nothing is kept
    signal accepted(string name)
    signal deleteRequested()
    signal dismissed()

    function show(promptText, name, canDelete, keepIfTappedAway) {
        prompt = promptText;
        deletable = canDelete;
        keepOnTapAway = keepIfTappedAway;
        field.text = String(name).substring(0, field.maximumLength);
        if (!__open)
            __focusBefore = Window.activeFocusItem;
        __open = true;
        field.forceActiveFocus();
        field.selectAll();
        shellKeyboard.symbols = false;
        shellKeyboard.shifted = true;
        Qt.inputMethod.show();
    }

    //! Text from the shell's keyboard, in place of the selection
    function typeText(t) {
        if (field.selectedText.length > 0)
            field.remove(field.selectionStart, field.selectionEnd);
        if (field.text.length + t.length > field.maximumLength)
            return;
        field.insert(field.cursorPosition, t);
    }
    function deleteBack() {
        if (field.selectedText.length > 0)
            field.remove(field.selectionStart, field.selectionEnd);
        else if (field.cursorPosition > 0)
            field.remove(field.cursorPosition - 1, field.cursorPosition);
    }

    function finish(keep, remove) {
        if (!__open)
            return;
        var name = field.text.trim();
        var hadFocus = field.activeFocus;
        Qt.inputMethod.hide();
        field.focus = false;
        __open = false;
        // Hand the keyboard back, or no item has it and the shell hears no
        // key - unless something else, like the lock screen, took it since
        if (hadFocus)
            (__focusBefore || dialog.parent).forceActiveFocus();
        __focusBefore = null;
        if (remove)
            deleteRequested();
        else if (keep && name.length > 0)
            accepted(name);
        dismissed();
    }

    visible: __open
    z: 1000

    // What the name field leaves of the keys stops here, or the launcher under
    // the dialog moves its selection with the arrows and launches it on Return,
    // which TextInput passes on even after accepting it. Keys that are neither,
    // such as the volume keys, go on.
    Keys.onPressed: (event) => {
        switch (event.key) {
        case Qt.Key_Left:
        case Qt.Key_Right:
        case Qt.Key_Up:
        case Qt.Key_Down:
        case Qt.Key_Return:
        case Qt.Key_Enter:
            event.accepted = true;
            break;
        default:
            event.accepted = event.text.length > 0;
        }
    }

    // the launcher dimmed, and every touch the dialog's while it is up
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 120 / 255)
    }
    MouseArea {
        anchors.fill: parent
        onClicked: dialog.finish(dialog.keepOnTapAway, false)
    }

    Rectangle {
        id: panel
        width: Math.min(520 * dialog.tpx, dialog.width - 2 * 18 * dialog.tpx)
        height: 150 * dialog.tpx
        x: Math.round((dialog.width - width) / 2)
        y: Math.round(dialog.height / 2 - 140 * dialog.tpx - height / 2)
        radius: 12 * dialog.tpx
        color: Qt.rgba(25 / 255, 25 / 255, 25 / 255, 235 / 255)
        border.width: 1.5 * dialog.tpx
        border.color: Qt.rgba(1, 1, 1, 90 / 255)

        // a tap on the panel itself is not a tap beside it
        MouseArea { anchors.fill: parent }

        Text {
            id: promptText
            x: 18 * dialog.tpx
            y: 9 * dialog.tpx
            width: parent.width - 36 * dialog.tpx
            height: 44 * dialog.tpx
            text: dialog.prompt
            color: Qt.rgba(1, 1, 1, 170 / 255)
            font.family: "Prelude"
            font.pixelSize: 18 * dialog.tpx
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }

        Image {
            id: trash
            objectName: "tabDeleteButton"
            visible: dialog.deletable
            width: 40 * dialog.tpx
            height: width
            anchors.right: parent.right
            anchors.rightMargin: 18 * dialog.tpx
            y: promptText.y + promptText.height + 4 * dialog.tpx
            // tab-delete-icon.png's normal state is its upper half
            source: Qt.resolvedUrl("../images/launcher/tab-delete-icon.png")
            sourceClipRect: Qt.rect(0, trashArea.pressed ? 32 : 0, 32, 32)
            smooth: true
            MouseArea {
                id: trashArea
                anchors.fill: parent
                onClicked: dialog.finish(false, true)
            }
        }

        // the box the name is typed in, 4 px inside its row
        Rectangle {
            x: 18 * dialog.tpx + 4 * dialog.tpx
            y: promptText.y + promptText.height + 4 * dialog.tpx
            width: (dialog.deletable ? trash.x - 10 * dialog.tpx : parent.width - 18 * dialog.tpx) - x - 4 * dialog.tpx
            height: parent.height - 18 * dialog.tpx - y - 4 * dialog.tpx
            radius: 6 * dialog.tpx
            color: Qt.rgba(0, 0, 0, 180 / 255)
            border.width: 1.5 * dialog.tpx
            border.color: Qt.rgba(140 / 255, 180 / 255, 1, 220 / 255)
            clip: true

            TextInput {
                id: field
                objectName: "tabNameField"
                anchors.fill: parent
                anchors.leftMargin: 8 * dialog.tpx
                anchors.rightMargin: 8 * dialog.tpx
                horizontalAlignment: TextInput.AlignHCenter
                verticalAlignment: TextInput.AlignVCenter
                maximumLength: 24
                color: Qt.rgba(1, 1, 1, 235 / 255)
                selectionColor: Qt.rgba(140 / 255, 180 / 255, 1, 0.5)
                font.family: "Prelude"
                font.bold: true
                font.pixelSize: 24 * dialog.tpx
                inputMethodHints: Qt.ImhNoPredictiveText
                onAccepted: dialog.finish(true, false)
                Keys.onEscapePressed: dialog.finish(dialog.keepOnTapAway, false)
            }
        }
    }

    ShellKeyboard {
        id: shellKeyboard
        objectName: "shellKeyboard"
        tpx: dialog.tpx
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        onTyped: function(t) { dialog.typeText(t); }
        onBackspace: dialog.deleteBack()
        onDone: dialog.finish(true, false)
    }
}
