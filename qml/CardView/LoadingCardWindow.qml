/*
 * Copyright (C) 2026 Herman van Hazendonk <github.com@herrie.org>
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

import QtQuick 2.0

/*
 * The window of an application that has none yet: what the card stack holds
 * while the application starts (CardLoading). On LunaSysMgr this was the
 * application's own CardWindow, in the stack before the application had
 * drawn into it, with CardLoading painted over it.
 *
 * It stands in for a surface wherever the card stack needs one, and
 * loadingCard tells the card view to leave it alone: it cannot be opened,
 * dragged or thrown away, and the application is told nothing about it.
 *
 * The splash is laid out at the size of the application's window and scaled
 * down with the card, as LunaSysMgr painted it on the window and then scaled
 * the card.
 */
Item {
    id: loadingCardWindow

    readonly property bool loadingCard: true

    property string appId: ""
    property alias appIcon: splash.appIcon
    property alias splashIcon: splash.splashIcon
    property alias splashBackground: splash.splashBackground

    // What the card stack expects of a window.
    property var userData: null
    readonly property int winId: 0
    readonly property int parentWinId: 0
    readonly property string type: "_WEBOS_WINDOW_TYPE_CARD"
    readonly property var windowProperties: ({})

    // The size the application's window will have.
    property real windowWidth: width
    property real windowHeight: height

    //! The splash fading out over the application's card, once it is there.
    readonly property bool fading: content.parent !== loadingCardWindow

    function changeSize(size) {
        windowWidth = size.width;
        windowHeight = size.height;
    }
    function takeFocus() {}

    //! Set userData from outside through this: on the Q25 (Qt 6.12, its QML
    //! cache) an assignment to it from another file was dropped without a
    //! word, while this one holds. The cause was not found; the host tests
    //! cannot show it.
    function setUserData(wrapper) {
        userData = wrapper;
    }

    //! Lay the splash over the application's own card and fade it out there
    //! after delay ms, then go: LunaSysMgr cross-faded CardLoading over the
    //! window once the application had drawn (CardLoading::finish).
    function fadeOver(cardItem, delay) {
        content.parent = cardItem;
        content.z = 1000;
        content.scale = Qt.binding(function() {
            return loadingCardWindow.windowWidth > 0 ? cardItem.width / loadingCardWindow.windowWidth : 1;
        });
        // A card is a little taller for its width than an open window: down to
        // its bottom edge, where the blank window showed.
        content.height = Qt.binding(function() {
            return Math.max(loadingCardWindow.windowHeight, content.scale > 0 ? cardItem.height / content.scale : 0);
        });
        // Gone with the card it is laid over, if that is closed before the
        // fade: setting parent does not make it the splash's owner.
        cardItem.Component.destruction.connect(loadingCardWindow.destroy);
        // Not a Timer of interval 0: on the device that never fires (Q25).
        if (delay > 0) {
            fadeDelay.interval = delay;
            fadeDelay.restart();
        } else {
            splash.state = "hidden";
        }
    }

    Timer {
        id: fadeDelay
        onTriggered: splash.state = "hidden"
    }

    Item {
        id: content
        objectName: "loadingCardContent"

        width: loadingCardWindow.windowWidth
        height: loadingCardWindow.windowHeight
        transformOrigin: Item.TopLeft
        scale: loadingCardWindow.windowWidth > 0 ? loadingCardWindow.width / loadingCardWindow.windowWidth : 1

        CardWindowSplash {
            id: splash
            objectName: "loadingCardSplash"
            anchors.fill: parent
            state: "visible"

            onHidden: {
                if (loadingCardWindow.fading)
                    loadingCardWindow.destroy();
            }
        }
    }
}
