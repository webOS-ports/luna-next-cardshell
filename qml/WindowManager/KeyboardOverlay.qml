/*
 * Copyright (C) 2013 Christophe Chapuis <chris.chapuis@gmail.com>
 * Copyright (C) 2013 Simon Busch <morphis@gravedo.de>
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
import LunaNext.Common 0.1
import WebOSCompositorBase 1.0
import WebOSCoreCompositor 1.0

Item {
    id: keyboardOverlayItem
    property var compositorInstance
    //! The shell's KeyboardService: whether there is a physical keyboard, and
    //! whether the keys are on screen in spite of it.
    property var keyboardStatus: null

    //! The keyboard's own window, the screen-sized one its keys are drawn into.
    //! Null until the input method has put one up; cleared again if it goes.
    property Item panelWindow: null

    /*!
     * \brief Where the keyboard is on screen, in this item's coordinates.
     *
     * An empty rectangle while no keyboard is showing. For anything the shell
     * draws above the keyboard - the edit overlay is one - to stay off it.
     *
     * The panel window is the whole of this item and mostly transparent: what is
     * keyboard is the strip its window mask leaves, which the compositor takes
     * as the input panel's rectangle. That rectangle outlives the keyboard,
     * though - hiding unmaps the window and leaves the last rectangle behind -
     * so it only counts while the window has something on screen. The keyboard
     * with nothing to show (keys hidden behind a physical keyboard, no candidate
     * bar) masks itself down to a single pixel, which is not a keyboard either.
     *
     * While one of the keyboard's popups is up the whole area is the keyboard's:
     * it is dimmed, and a press anywhere in it is a press that closes the popup.
     */
    readonly property rect keyboardRect: keysKeptDown ? Qt.rect(0, 0, 0, 0) : panelArea
    readonly property rect panelArea: {
        var none = Qt.rect(0, 0, 0, 0);

        if (!keyboardOverlayItem.visible)
            return none;

        if (surfaceShowing(overlayBackgroundArea.associatedPopupWindow))
            return Qt.rect(0, 0, keyboardOverlayItem.width, keyboardOverlayItem.height);

        var window = keyboardOverlayItem.panelWindow;
        var inputMethod = compositorInstance ? compositorInstance.inputMethod : null;
        if (!window || !window.visible || !surfaceShowing(window) || !inputMethod)
            return none;

        var panel = inputMethod.panelRect;
        if (panel.width <= 1 || panel.height <= 1)
            return none;

        return Qt.rect(window.x + panel.x, window.y + panel.y, panel.width, panel.height);
    }

    /*!
     * \brief Close the keyboard, if there is one to close.
     *
     * Returns whether there was, so that back can stop there: see
     * CardsArea.backHandler. The application keeps its focus and, where the
     * compositor can take away the keys alone, the field its input: it can still
     * be pasted into. A tap on the field brings the keyboard back. Coming back to
     * the application does not: see dismissedOn.
     *
     * The suggestion bar on its own, under a physical keyboard, stays and does
     * not count. It is up for as long as a field has the focus, so every back
     * out of a field would take two swipes.
     */
    function dismissKeyboard() {
        var popup = overlayBackgroundArea.associatedPopupWindow;
        if (keyboardOverlayItem.visible && surfaceShowing(popup)) {
            compositorInstance.closeWindow(popup);
            overlayBackgroundArea.associatedPopupWindow = null;
            return true;
        }

        // The bar is 5.5 gu (webos-keyboard's wordribbonHeight), and no set of
        // keys is anywhere near as low as this.
        if (keyboardOverlayItem.keyboardRect.height <= Units.gu(8))
            return false;

        // Keys brought up beside a physical keyboard, its Sym page among them,
        // are put away as they were asked for. The field keeps its input: the
        // physical keys are typed through the input method too, and without it
        // lose their Alt and Sym characters, capitals and suggestions.
        if (keyboardStatus && keyboardStatus.hardwareKeyboardPresent
                && keyboardStatus.onScreenKeyboardForced) {
            keyboardStatus.setOnScreenKeyboardForced(false);
            return true;
        }

        dismissedOn = compositorInstance.inputMethod.targetSurfaceItem;
        takeKeysDown();
        return true;
    }

    //! Ends the field's input only where the keys alone cannot be taken away
    function takeKeysDown() {
        if (!hideKeys())
            compositorInstance.inputMethod.deactivate();
    }

    //! The keys are back without the window having come back: they were asked for
    readonly property bool keysShown: keyboardRect.height > Units.gu(8)
    onKeysShownChanged: {
        if (keysShown && !focusReturned.running
                && compositorInstance.inputMethod.targetSurfaceItem === dismissedOn)
            dismissedOn = null;
    }

    /*!
     * \brief The window whose keyboard was closed with dismissKeyboard().
     *
     * Its field still has the application's focus, so the application asks for
     * the keyboard again each time its window gets the focus back: opening its
     * card, or unlocking, put up a keyboard that had just been closed. A request
     * that comes with the focus is turned down for as long as this is set. One
     * at any other time is a field that was tapped, and ends it.
     */
    property Item dismissedOn: null

    Connections {
        target: keyboardOverlayItem.dismissedOn
        function onActiveFocusChanged() {
            if (keyboardOverlayItem.dismissedOn.activeFocus)
                focusReturned.restart();
            else
                focusReturned.stop();
        }
    }

    // The request follows the focus by some 10 ms on a Xperia X. Longer than
    // that for a busy device, and shorter than it takes to tap a field in a card
    // that is still opening.
    Timer {
        id: focusReturned
        interval: 400
    }

    Connections {
        target: keyboardOverlayItem.compositorInstance ? keyboardOverlayItem.compositorInstance.inputMethod : null
        ignoreUnknownSignals: true
        function onActiveChanged() {
            var inputMethod = keyboardOverlayItem.compositorInstance.inputMethod;
            // Another window's field, or one of the shell's own, says nothing
            // about this one
            if (!inputMethod.active || !keyboardOverlayItem.dismissedOn
                    || inputMethod.targetSurfaceItem !== keyboardOverlayItem.dismissedOn)
                return;
            if (focusReturned.running)
                // Not from in here: the activation is still being carried out.
                Qt.callLater(keyboardOverlayItem.takeKeysDown);
            else
                keyboardOverlayItem.dismissedOn = null;
        }
    }

    /*!
     * \brief Take the keys down and leave the field its input.
     *
     * The application can still be typed and pasted into, and a tap on the field
     * has it ask for the keys again. Returns whether that is what happened: not
     * under a physical keyboard, whose suggestion bar would go and which types
     * through the input method too, nor on a compositor that cannot. A keyboard
     * that cannot be typed on - a slider that is closed - or beside which the
     * on-screen one was asked for has the keys on screen like any other device.
     */
    function hideKeys() {
        var inputMethod = compositorInstance ? compositorInstance.inputMethod : null;
        if (!inputMethod || !inputMethod.active || typeof inputMethod.hidePanel !== "function"
                || (keyboardStatus && keyboardStatus.hardwareKeyboardUsable
                    && !keyboardStatus.onScreenKeyboardForced))
            return false;

        inputMethod.hidePanel();
        return true;
    }

    /*!
     * \brief Keep the keys down through a hold on a field.
     *
     * It is to raise the edit pill, but an application may ask for the keys on
     * it, before or after: Chromium does when the hold focuses the field, or
     * moves its caret, and Qt when the finger lifts. While that finger is down
     * and for a moment after, or until the next press, they are sent away as
     * they come, and are neither seen nor in the way meanwhile.
     */
    function keepKeysDown() {
        if (!hideKeys())
            return;

        keysKeptDown = true;
        keptAtMost.restart();
        if (fingerDown)
            keepingDown.stop();
        else
            keepingDown.restart();
    }
    function letKeysUp() {
        keysKeptDown = false;
        keepingDown.stop();
        keptAtMost.stop();
    }

    //! Whether the keys are being kept down
    property bool keysKeptDown: false

    //! Whether a finger is on the application: the shell says. A new press may
    //! be for the keys, and the one that holds lifts whenever it likes.
    property bool fingerDown: false
    onFingerDownChanged: {
        if (fingerDown)
            letKeysUp();
        else if (keysKeptDown)
            keepingDown.restart();
    }

    // From the finger lifting, or from the hold when there is none
    Timer {
        id: keepingDown
        interval: 1000
        onTriggered: keyboardOverlayItem.letKeysUp()
    }
    // A finger that is never seen to lift does not keep them down for good
    Timer {
        id: keptAtMost
        interval: 10000
        onTriggered: keyboardOverlayItem.letKeysUp()
    }
    opacity: keysKeptDown ? 0 : 1
    onPanelAreaChanged: if (keysKeptDown && panelArea.height > 0) hideKeys()

    //! Whether a keyboard window has anything on screen: a WebOSSurfaceItem whose
    //! surface is mapped. Hiding the window unmaps it.
    function surfaceShowing(window) {
        return !!window && !!window.surface && window.surface.hasContent;
    }

    WindowModel {
        id: listKeyboardsModel
        surfaceSource: compositorInstance.surfaceModel
        windowType: "_WEBOS_WINDOW_TYPE_KEYBOARD"

        onRowsInserted: (index, first, last) => {
            appendKeyboardWindow(listKeyboardsModel.get(last));
        }
    }

    Rectangle {
        id: overlayBackgroundArea
        anchors.fill: parent
        color: "grey"
        opacity: 0.2
        visible: associatedPopupWindow !== null
        property Item associatedPopupWindow
        MouseArea {
            anchors.fill: overlayBackgroundArea
            onClicked: {
                compositorInstance.closeWindow(overlayBackgroundArea.associatedPopupWindow);
                overlayBackgroundArea.associatedPopupWindow = null;
            }
        }
    }

    onWidthChanged:  updateOverlaySizes();
    onHeightChanged: updateOverlaySizes();

    function updateOverlaySizes() {
        console.log("new keyboard overlay window size = " + keyboardOverlayItem.width +"x"+ keyboardOverlayItem.height);
        for( var i = 0; i < listKeyboardsModel.count; ++i ) {
            var window = listKeyboardsModel.get(i);
            if(!window.isPopup) {
                window.changeSize(Qt.size(keyboardOverlayItem.width, keyboardOverlayItem.height));
            }
        }
    }

    function appendKeyboardWindow(window) {
        console.log("KeyboardOverlay: adding " + window);

        window.parent = keyboardOverlayItem;
        if(!window.isPopup) {
            window.anchors.fill = keyboardOverlayItem;
            window.changeSize(Qt.size(keyboardOverlayItem.width, keyboardOverlayItem.height));
            keyboardOverlayItem.panelWindow = window;
        }
        else {
            window.anchors.centerIn = keyboardOverlayItem;
            overlayBackgroundArea.associatedPopupWindow = window;
        }
    }
}
