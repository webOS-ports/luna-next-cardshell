/* @@@LICENSE
*
*      Copyright (c) 2009-2013 LG Electronics, Inc.
*
* Licensed under the Apache License, Version 2.0 (the "License");
* you may not use this file except in compliance with the License.
* You may obtain a copy of the License at
*
* http://www.apache.org/licenses/LICENSE-2.0
*
* Unless required by applicable law or agreed to in writing, software
* distributed under the License is distributed on an "AS IS" BASIS,
* WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
* See the License for the specific language governing permissions and
* limitations under the License.
*
* LICENSE@@@ */

import QtQuick 2.15
import LunaNext.Common 0.1

Item {
    property bool isPIN: false;
    property int maxPINLength:  30
    property int maxPassLength: 30
    //! With what an input method has not committed yet: in T9 the last letter
    //! waits there, and Done would leave it out.
    readonly property string enteredText: inputField.text + inputField.preeditText

    //! The compositor's input method, for the on-screen keyboard. The shell is
    //! not one of the clients it is offered to, so without this the field only
    //! takes a hardware keyboard.
    property var inputMethod: null
    property string keyboardSource: "PasswordKeyboard.qml" // for tests, which have no InputMethodBridge
    //! Whether the password is being asked for
    readonly property bool wanted: !isPIN && visible && enabled && !!inputMethod
    onWantedChanged: _useKeyboard(wanted)

    //! Enter, on the keyboard
    signal accepted()

    function _useKeyboard(use) {
        if (keyboard.item)
            keyboard.item.active = use;
    }

    height: isPIN ? inputField.height + Units.gu(12/10) : Units.gu(50/10)

    function keyInput(keyText, isNumber) {
        if(inputField.text.length < (isPIN ? maxPINLength : maxPassLength)) {
            if(!isPIN || (isNumber)) {
                inputField.text = inputField.text.concat(keyText);
            }
        }
    }

    function clearAll() {
        inputField.text = "";
    }

    function deleteOne() {
        if(inputField.text.length > 0) {
            inputField.text = inputField.text.slice(0, inputField.text.length-1);
        }
    }

    function setHintText(hint) {
        hintText.text = hint;
    }

    BorderImage {
        visible: !isPIN;
        source: "../images/pin/password-lock-field.png"
        width: parent.width;
        height: parent.height;
        border { left: Units.gu(30/10); top: Units.gu(10/10); right: Units.gu(30/10); bottom: Units.gu(10/10) }
        smooth: true
    }

    Loader {
        id: keyboard
        active: !isPIN && !!inputMethod
        source: keyboardSource
        onLoaded: {
            item.inputMethod = inputMethod;
            item.field = inputField;
            _useKeyboard(wanted);
        }
    }

    TextInput {
        id: inputField;
        onTextChanged: if (keyboard.item) keyboard.item.update()
        onAccepted: parent.accepted()
        width: parent.width - Units.gu(16/10);
        anchors.verticalCenter: parent.verticalCenter;
        anchors.horizontalCenter: parent.horizontalCenter;
        echoMode: TextInput.Password;
        passwordCharacter: "•"
        cursorVisible: !isPIN;
        cursorPosition: text.length;
        activeFocusOnPress: !isPIN;
        focus: !isPIN && visible;
        horizontalAlignment: isPIN ? TextInput.AlignHCenter : TextInput.AlignLeft;
        color: isPIN ? "#FFF" : "#000";
        font.bold: true;
        font.pixelSize: FontUtils.sizeToPixels("large")//18
        //font.letterSpacing is disabled due to LNC crash on TP currently
        //font.letterSpacing: 2
        font.family: "Prelude"

        // A tap brings the keyboard back after it was closed, or went to another field
        TapHandler {
            enabled: wanted
            onTapped: {
                _useKeyboard(false);
                _useKeyboard(true);
            }
        }
    }

    Text {
        id: hintText
        visible: enteredText.length == 0;
        color: "#9C9C9C";
        font.pixelSize: FontUtils.sizeToPixels("large")
        font.family: "Prelude"
        width: parent.width - Units.gu(20/10);
        anchors.verticalCenter: parent.verticalCenter
        anchors.horizontalCenter: parent.horizontalCenter
        horizontalAlignment: isPIN ? Text.AlignHCenter : Text.AlignLeft;
        text: isPIN ? "Enter PIN" : " Enter Password"; // Localize this
    }
}

