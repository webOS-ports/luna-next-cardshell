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

import QtQuick 2.0
import QtQml 2.2
import LunaNext.Common 0.1

MenuListEntry {
    id: dateElement
    property int ident: 0

    // The date only shows while the system menu is open. It is brought up to
    // date each time the menu opens and, should it stay open over midnight,
    // when the day changes, rather than every 30 s whether open or not.
    onVisibleChanged: refresh()
    onLocaleNameChanged: updateText()

    // The user's locale ("en_us"). Qt 6 has no Qt.DefaultLocaleLongDate any
    // more, which left the short date ("12/1/26"), and the shell runs with
    // LANG=C, so the long date has to be asked of the locale the user chose.
    property string localeName: typeof preferences !== "undefined" && preferences ? preferences.locale : ""

    function updateText() {
        dateText.text = Qt.formatDate(new Date, Qt.locale(localeName), Locale.LongFormat);
    }
    Component.onCompleted: refresh()

    function refresh() {
        updateText();
        if (!visible) {
            updateTimer.stop();
            return;
        }
        var now = new Date();
        var midnight = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
        updateTimer.interval = midnight - now + 50;
        updateTimer.restart();
    }

    Timer {
        id: updateTimer
        repeat: false
        onTriggered: refresh()
    }
    property alias _updateTimer: updateTimer  // for the tests

    selectable: false
    content:
        Text {
            id: dateText
            x: ident;
            // A long date gets smaller, not cut off
            width: dateElement.width - 2 * ident
            fontSizeMode: Text.HorizontalFit
            elide: Text.ElideRight
            color: "#AAA";
            font.bold: false;
            font.pixelSize: FontUtils.sizeToPixels("medium") //16
            font.family: "Prelude"
        }
}
