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
 * Backspace (which repeats while it is held), Space and Done. A hardware
 * keyboard keeps working beside it.
 *
 * One touch area serves all the keys: a MouseArea in each follows only one
 * finger, so keys whose presses overlapped, as they do in fast typing, were
 * lost. A finger has the key nearest to it, the gaps included, and may slide
 * to another; the key types when the finger lifts, or as soon as another
 * finger comes down, so the letters keep their order.
 *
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

    //! The keys under a finger, by touch point id: { pointId: key }
    property var __held: ({})

    onVisibleChanged: if (!visible) __releaseAll()
    function __releaseAll() {
        backspaceRepeat.stop();
        __held = {};
    }
    function __hold(pointId, key) {
        var held = Object.assign({}, __held);
        if (key)
            held[pointId] = key;
        else
            delete held[pointId];
        __held = held;
        if (!Object.values(held).includes(backspaceRepeat.key))
            backspaceRepeat.stop();
    }

    //! The key nearest to a point
    function __keyAt(x, y) {
        var best = null, bestDistance = Infinity;
        for (var r = 0; r < keyRows.children.length; ++r) {
            var row = keyRows.children[r];
            for (var k = 0; k < row.children.length; ++k) {
                var key = row.children[k];
                if (key.isKey !== true || !key.visible)
                    continue;
                var at = key.mapToItem(keyboard, 0, 0);
                var dx = Math.max(at.x - x, 0, x - at.x - key.width);
                var dy = Math.max(at.y - y, 0, y - at.y - key.height);
                var distance = dx * dx + dy * dy;
                if (distance < bestDistance) {
                    best = key;
                    bestDistance = distance;
                }
            }
        }
        return best;
    }

    function __press(point) {
        // the keys other fingers are still on come first
        for (var id in __held)
            __release(id);
        var key = __keyAt(point.x, point.y);
        if (!key)
            return;
        if (key.repeats) {
            backspaceRepeat.key = key;
            backspaceRepeat.interval = 500;
            backspaceRepeat.restart();
        }
        __hold(point.pointId, key);
        if (key.repeats)
            key.tapped();
    }
    function __move(point) {
        var key = __held[point.pointId];
        if (!key || key.repeats)
            return;
        var now = __keyAt(point.x, point.y);
        // sliding onto Backspace deletes nothing
        if (now && now !== key && !now.repeats)
            __hold(point.pointId, now);
    }
    function __release(pointId) {
        var key = __held[pointId];
        if (!key)
            return;
        __hold(pointId, null);
        if (!key.repeats)
            key.tapped();
    }

    Timer {
        id: backspaceRepeat
        property Item key: null
        repeat: true
        onTriggered: {
            interval = 80;
            key.tapped();
        }
    }

    component Key: Rectangle {
        id: key
        readonly property bool isKey: true
        //! Types when pressed, and again and again while held
        property bool repeats: false
        readonly property bool pressed: Object.values(keyboard.__held).includes(key)
        property string label
        property bool special: false
        //! The blue of the key that finishes
        property bool accent: false
        signal tapped()
        width: keyboard.keyWidth
        height: keyboard.keyHeight
        radius: 4 * keyboard.tpx
        color: accent ? (key.pressed ? Qt.rgba(110 / 255, 150 / 255, 230 / 255, 1) : Qt.rgba(60 / 255, 100 / 255, 190 / 255, 1))
             : key.pressed ? Qt.rgba(120 / 255, 120 / 255, 128 / 255, 1)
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
    }

    // every touch here is the keyboard's, not a tap beside the dialog
    MultiPointTouchArea {
        anchors.fill: parent
        onPressed: (points) => points.forEach(keyboard.__press)
        onUpdated: (points) => points.forEach(keyboard.__move)
        onReleased: (points) => points.forEach((point) => keyboard.__release(point.pointId))
        onCanceled: keyboard.__releaseAll()
    }

    Column {
        id: keyRows
        anchors.horizontalCenter: parent.horizontalCenter
        y: keyboard.gap
        spacing: keyboard.gap

        Repeater {
            model: 3
            Row {
                id: keyRow
                readonly property int rowIndex: index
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
                    // both layers have as many keys in a row: the same keys
                    // serve them, and stay where they are under a finger
                    model: keyboard.letterRows[keyRow.rowIndex].length
                    Key {
                        readonly property string character: keyboard.rows[keyRow.rowIndex][index]
                        objectName: "shellKey_" + character
                        label: keyboard.shifted && !keyboard.symbols ? character.toUpperCase() : character
                        onTapped: {
                            keyboard.typed(label);
                            // a digit first leaves the capital for the first letter
                            if (!keyboard.symbols)
                                keyboard.shifted = false;
                        }
                    }
                }
                Key {
                    visible: index === 2
                    objectName: index === 2 ? "shellKeyBackspace" : ""
                    width: keyboard.keyWidth * 1.5 + keyboard.gap / 2
                    special: true
                    repeats: true
                    // drawn: the images' fonts have no U+232B, and showed a box
                    Canvas {
                        anchors.centerIn: parent
                        width: 22 * keyboard.tpx
                        height: 14 * keyboard.tpx
                        onPaint: {
                            var c = getContext("2d");
                            var line = 2 * keyboard.tpx, middle = height / 2;
                            c.reset();
                            c.strokeStyle = "white";
                            c.lineWidth = line;
                            c.moveTo(width, middle);
                            c.lineTo(line, middle);
                            c.moveTo(middle + line, line);
                            c.lineTo(line, middle);
                            c.lineTo(middle + line, height - line);
                            c.stroke();
                        }
                    }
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
