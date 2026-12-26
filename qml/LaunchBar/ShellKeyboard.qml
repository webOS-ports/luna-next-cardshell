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
 * A small keyboard the shell draws itself, for the few things typed into the
 * shell's own QML (a tab's name). LuneOS's on-screen keyboard (Maliit) only
 * comes up for an app's window: the compositor hands it the text input of a
 * Wayland surface, and the shell's own items are not one, so a TextInput in
 * the shell never gets it. Once the compositor gives its own items the
 * system keyboard, this can go.
 *
 * QWERTY letters with a one-shot Shift, a layer of digits and punctuation,
 * Backspace, Space and Done. A hardware keyboard keeps working beside it.
 * Sizes are in TouchPad pixels, times tpx: keys at most 64 wide and 48 tall,
 * narrower to fit ten across a phone.
 */
Rectangle {
    id: keyboard

    property real tpx: 1
    //! The next letter is a capital
    property bool shifted: true
    property bool symbols: false

    signal typed(string text)
    signal backspace()
    signal done()

    readonly property real gap: 6 * tpx
    readonly property real keyWidth: Math.min(64 * tpx, (width - 11 * gap) / 10)
    readonly property real keyHeight: 48 * tpx

    height: 4 * keyHeight + 5 * gap
    color: Qt.rgba(20 / 255, 20 / 255, 22 / 255, 245 / 255)

    // a touch here is the keyboard's, not a tap beside the dialog
    MouseArea { anchors.fill: parent }

    readonly property var letterRows: [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"]
    ]
    readonly property var symbolRows: [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "&", "@", "\""],
        [".", ",", "?", "!", "'", "+", "#"]
    ]
    readonly property var rows: symbols ? symbolRows : letterRows

    component Key: Rectangle {
        id: key
        property string label
        property bool special: false
        //! The blue of the key that finishes
        property bool accent: false
        signal tapped()
        width: keyboard.keyWidth
        height: keyboard.keyHeight
        radius: 4 * keyboard.tpx
        color: accent ? (area.pressed ? Qt.rgba(110 / 255, 150 / 255, 230 / 255, 1) : Qt.rgba(60 / 255, 100 / 255, 190 / 255, 1))
             : area.pressed ? Qt.rgba(120 / 255, 120 / 255, 128 / 255, 1)
             : special ? Qt.rgba(48 / 255, 48 / 255, 52 / 255, 1) : Qt.rgba(72 / 255, 72 / 255, 78 / 255, 1)
        border.width: Math.max(1, keyboard.tpx)
        border.color: Qt.rgba(1, 1, 1, 0.12)
        Text {
            anchors.centerIn: parent
            text: key.label
            color: "white"
            font.family: "Prelude"
            font.pixelSize: (key.label.length > 1 ? 15 : 21) * keyboard.tpx
            font.bold: key.label.length > 1
        }
        MouseArea {
            id: area
            anchors.fill: parent
            onClicked: key.tapped()
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: keyboard.gap
        spacing: keyboard.gap

        Repeater {
            model: 3
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: keyboard.gap

                Key {
                    visible: index === 2
                    objectName: index === 2 ? "shellKeyShift" : ""
                    width: keyboard.keyWidth * 1.5 + keyboard.gap / 2
                    special: !keyboard.shifted || keyboard.symbols
                    label: keyboard.symbols ? "" : "\u21E7"
                    onTapped: if (!keyboard.symbols) keyboard.shifted = !keyboard.shifted
                }
                Repeater {
                    model: keyboard.rows[index]
                    Key {
                        objectName: "shellKey_" + modelData
                        label: keyboard.shifted && !keyboard.symbols ? modelData.toUpperCase() : modelData
                        onTapped: {
                            keyboard.typed(label);
                            keyboard.shifted = false;
                        }
                    }
                }
                Key {
                    visible: index === 2
                    objectName: index === 2 ? "shellKeyBackspace" : ""
                    width: keyboard.keyWidth * 1.5 + keyboard.gap / 2
                    special: true
                    label: "\u232B"
                    onTapped: keyboard.backspace()
                }
            }
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: keyboard.gap
            Key {
                objectName: "shellKeySymbols"
                width: keyboard.keyWidth * 2 + keyboard.gap
                special: true
                label: keyboard.symbols ? "ABC" : "123"
                onTapped: keyboard.symbols = !keyboard.symbols
            }
            Key {
                objectName: "shellKeySpace"
                width: keyboard.keyWidth * 5 + keyboard.gap * 4
                label: ""
                onTapped: keyboard.typed(" ")
            }
            Key {
                objectName: "shellKeyDone"
                width: keyboard.keyWidth * 3 + keyboard.gap * 2
                accent: true
                label: "Done"
                onTapped: keyboard.done()
            }
        }
    }
}
