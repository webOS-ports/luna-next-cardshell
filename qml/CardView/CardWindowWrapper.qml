/*
 * Copyright (C) 2013 Simon Busch <morphis@gravedo.de>
 * Copyright (C) 2013 Christophe Chapuis <chris.chapuis@gmail.com>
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
import QtQuick.Effects

import LunaNext.Common 0.1
import WebOSCompositorBase 1.0

import "../Utils"
import "../WindowStateStub.js" as WindowState

FocusScope {
    id: cardWrapperItem

    // the window app that will be wrapped in this window container
    property alias wrappedWindow: childWrapper.wrappedChild

    // a backlink to the cardView instance
    property Item cardView

    //   Available window states:
    //    * Carded
    //    * Maximized
    //    * Fullscreen
    property int windowState: WindowState.Carded

    property bool isFullScreenMode: false

    //! The sizes an open card ends at, from its delegate. The client is told
    //! these, not the size the card has while it is on its way there.
    property size maximizedSize
    property size fullscreenSize

    //! The application's appinfo.json, as getAppInfo gives it: {} until it
    //! comes, or when it could not be had. Asked for once, when the wrapper
    //! gets the application's window; read it here rather than asking again.
    readonly property var appInfo: __appInfo
    //! The application appInfo is for, "" until it came.
    readonly property string appInfoFor: __appInfoFor
    property var __appInfo: ({})
    property string __appInfoFor: ""
    property string __asking: ""

    //! The card of an application that is still starting (LoadingCardWindow):
    //! it cannot be opened, dragged or thrown away.
    readonly property bool loadingCard: !!wrappedWindow && wrappedWindow.loadingCard === true
    //! How far the card is below its place, from 0 (in it) to 1 (just off
    //! the bottom of the screen): where LunaSysMgr kept a new card until it
    //! was shown (CardWindowManager::setActiveCardOffScreen).
    property real loadingOffset: 0

    // this is the radius that should be applied to the corners of this window container:
    // the card view's, shrunk with the card as LunaSysMgr's did, so a card has
    // the same corners as the window it is a picture of
    property real cornerRadius: cardView && cardView.width > 0 ? cardView.cornerRadius * width / cardView.width
                                                               : 0
    property bool useShaderCorner: true

    //! The card is on its way between its place in the stack and the whole
    //! screen (CardWindowDelegate). Its corners are drawn off screen: with
    //! textures that followed its size, new ones were made and the corner
    //! images loaded again for every frame, and it opened at 30 frames a
    //! second on the SM-T713. They keep the size of the open card meanwhile,
    //! and while it is open, so they are there when it is minimized.
    property bool resizing: false
    readonly property size __openSize: Qt.size(Math.max(maximizedSize.width, fullscreenSize.width),
                                               Math.max(maximizedSize.height, fullscreenSize.height))
    readonly property bool __fixedTextures: (resizing || !useShaderCorner) && __openSize.width > 0 && __openSize.height > 0
    readonly property real __cornerImageSize: __fixedTextures && cardView ? cardView.cornerRadius : cornerRadius

    signal clicked();
    signal startDrag();
    signal stopDrag();

    // Drag management
    Drag.active: false
    Drag.source: cardWrapperItem
    // A simple container, to facilite the wrapping
    Item {
        id: childWrapper
        property Item wrappedChild

        anchors.fill: parent;
        visible: !cardWrapperItem.useShaderCorner

        function setWrappedChild(window) {
            childWrapper.wrappedChild = window;
            childWrapper.children = [ window ];

            if( window ) {
                window.parent = childWrapper;

                /* This resizes only the quick item which contains the child surface but
                 * doesn't really resize the client window */
                window.anchors.fill = childWrapper;

                /* Resize the real client window to have the right size */
                window.changeSize(Qt.size(cardView.defaultWindowWidth, cardView.defaultWindowHeight));
            }
        }
    }
    // Rounded corners (static version)
    RoundedItem {
        id: cornerStaticMask
        anchors.fill: cardWrapperItem
        visible: !useShaderCorner && windowState !== WindowState.Fullscreen
        cornerRadius: cardWrapperItem.cornerRadius
        imageSize: cardWrapperItem.__cornerImageSize
    }
    // The same corners, as the mask of the shader version. MultiEffect samples
    // its mask as a texture, so the mask has to be a layer - and one that stays
    // on: when the layer was switched off for a maximized window and back on
    // for the card, MultiEffect kept sampling the texture of the old layer, so
    // every card that had been maximized once lost its corners.
    RoundedItem {
        id: cornerShaderMask
        objectName: "cornerShaderMask"
        anchors.fill: cardWrapperItem
        visible: false
        cornerRadius: cardWrapperItem.cornerRadius
        imageSize: cardWrapperItem.__cornerImageSize
        layer.enabled: true
        layer.textureSize: cardWrapperItem.__fixedTextures ? cardWrapperItem.__openSize : Qt.size(0, 0)
    }
    // The window with a transparent pixel round it, so the edge of a card
    // tilted in a stack is filtered instead of drawn as a staircase.
    // MultiEffect's own paddingRect cannot do this: it sizes the padded source
    // from the window before the window has followed a resize, and never
    // again, so after a maximize the card showed a squeezed window.
    // Not live while maximized, so the window is not also drawn off screen.
    ShaderEffectSource {
        id: paddedWindow
        objectName: "paddedWindow"
        anchors.fill: cardWrapperItem
        anchors.margins: -1
        visible: false
        sourceItem: childWrapper
        live: useShaderCorner
        sourceRect: Qt.rect(-1, -1, childWrapper.width + 2, childWrapper.height + 2)
        textureSize: cardWrapperItem.__fixedTextures ? Qt.size(cardWrapperItem.__openSize.width + 2, cardWrapperItem.__openSize.height + 2)
                                                     : Qt.size(0, 0)
    }
    // Rounded corners (shader version)
    MultiEffect {
        anchors.fill: paddedWindow
        source: paddedWindow
        maskEnabled: true
        maskInverted: true
        maskSource: cornerShaderMask
        // By default the mask cuts at the first non-zero alpha, which throws
        // away the antialiased rim of the corner images; fade across it instead.
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
        visible: useShaderCorner
    }

    MouseArea {
        id: dragMouseArea
        objectName: "cardHoldArea"
        anchors.fill: cardWrapperItem

        enabled: cardWrapperItem.windowState === WindowState.Carded && !cardWrapperItem.loadingCard
        /*
        enabled: slidingCardDelegate.isCurrentItem &&
                 slidingCardDelegate.windowUserData && slidingCardDelegate.windowUserData.windowState === WindowState.Carded
        */
        property bool held: false;

        // How long a card is held before it lifts to be dragged: 500 ms on
        // webOS 2.2.4 (Qt 4.6.1's tap-and-hold), 700 ms on LunaCE (Qt 4.8's
        // default, never set). MouseArea's own is 800 ms.
        pressAndHoldInterval: Settings.tabletUi ? 700 : 500

        drag.target: held ? cardWrapperItem : undefined
        drag.axis: Drag.XAndYAxis
        drag.filterChildren: true
        // The card stays under the finger, as on LunaSysMgr: smoothed, it
        // trails it by the drag threshold, and so does where it is dropped.
        drag.smoothed: false

        onClicked: {
            cardWrapperItem.clicked();
        }

        onPressAndHold: (mouse) => {
            // switch to drag'n'drop state
            console.log("Card wrapper: press and hold");

            mouse.accepted = true;
            cardWrapperItem.Drag.hotSpot.x = mouse.x
            cardWrapperItem.Drag.hotSpot.y = mouse.y
            held = true;
            // Active before anyone hears of it, so that the card view can
            // still refuse the drag with cancelDrag().
            cardWrapperItem.Drag.active = true;
            cardWrapperItem.startDrag();
        }
        onReleased: {
            // stop the drag'n'drop
            if( held ) {
                console.log("Card wrapper: released drag");
                cardWrapperItem.Drag.drop();
                cardWrapperItem.cancelDrag();
            }
        }
        // The touch can be taken away (a flickable, a gesture, a popup): a
        // drag left active would leave the card out of its group for good.
        onCanceled: if( held ) cardWrapperItem.cancelDrag();
    }

    //! End a drag of this card without dropping it anywhere
    function cancelDrag() {
        if( !dragMouseArea.held && !cardWrapperItem.Drag.active )
            return;
        cardWrapperItem.Drag.active = false;
        dragMouseArea.held = false;
        cardWrapperItem.stopDrag();
    }

    state: windowState === WindowState.Fullscreen ? "fullscreen" : windowState === WindowState.Maximized ? "maximized" : "card"
    states: [
        State {
           name: "card"
           PropertyChanges { target: cardWrapperItem; Keys.forwardTo: [] }
           StateChangeScript { script: loseFocus() }
        },
        State {
           name: "maximized"
           PropertyChanges { target: cardWrapperItem; Keys.forwardTo: [ wrappedWindow ] }
           StateChangeScript { script: takeFocus() }
        },
        State {
           name: "fullscreen"
           PropertyChanges { target: cardWrapperItem; Keys.forwardTo: [ wrappedWindow ] }
           StateChangeScript { script: takeFocus() }
       }
    ]

    Connections {
        target: cardView
        function onDefaultWindowWidthChanged() {
            syncClientWindowSizeLater();
        }
        function onDefaultWindowHeightChanged() {
            syncClientWindowSizeLater();
        }
    }

    // An app asks for its card to cover the whole screen, status bar
    // included, with the window property "LuneOS_fullscreen" set to "true"
    // (a video player while it plays); "false" gives the bar back. Window
    // properties arrive as strings, and can be set before the window is
    // wrapped. Only a change of this one property counts, so a new title
    // does not undo enableFullScreenMode().
    readonly property string fullScreenProperty: {
        var properties = wrappedWindow ? wrappedWindow.windowProperties : null;
        return (properties && properties["LuneOS_fullscreen"] !== undefined) ? String(properties["LuneOS_fullscreen"]) : "";
    }
    onFullScreenPropertyChanged: cardView.setFullScreenMode(wrappedWindow, fullScreenProperty === "true")

    function setWrappedWindow(window) {
        childWrapper.setWrappedChild(window);
        askAppInfo();
        if( window ) {
            if( window.loadingCard )
                window.setUserData(cardWrapperItem); // see LoadingCardWindow
            else
                window.userData = this
            // The property was read before there was a userData to set.
            if (fullScreenProperty === "true")
                cardView.setFullScreenMode(window, true);
        }
    }

    //! Take the app info of appId that another card of it asked for (a
    //! loading card's, for the window that takes its place).
    function takeAppInfo(appId, info) {
        if( appId === "" || !info )
            return;
        __appInfoFor = appId;
        __appInfo = info;
    }

    // An application window gets its appId late when the shell has to look
    // it up (AppMenu); ask then.
    Connections {
        target: cardWrapperItem.wrappedWindow
        ignoreUnknownSignals: true
        function onAppIdChanged() { cardWrapperItem.askAppInfo(); }
    }

    //! Ask for the app info, unless it is here or asked for already. The
    //! wrapper asks when it gets its window; an ask that failed is made
    //! again when the card is opened (CardView) or the app menu needs it.
    function askAppInfo() {
        var appId = wrappedWindow && wrappedWindow.appId ? String(wrappedWindow.appId) : "";
        if( appId === "" || appId === __appInfoFor || appId === __asking )
            return;
        if( !cardView || typeof cardView.lookUpAppInfo !== "function" )
            return;
        __asking = appId;
        cardView.lookUpAppInfo(appId, function (info) {
            if( !cardWrapperItem )      // the card went meanwhile
                return;
            if( cardWrapperItem.__asking === appId )
                cardWrapperItem.__asking = "";
            var current = cardWrapperItem.wrappedWindow ? String(cardWrapperItem.wrappedWindow.appId) : "";
            if( !info || current !== appId )
                return;
            // appInfoFor first: whoever hears appInfo change checks it.
            cardWrapperItem.__appInfoFor = appId;
            cardWrapperItem.__appInfo = info;
        });
    }

    function setAsCurrentWindow() {
        cardView.setCurrentCard(wrappedWindow);
    }
    
    function syncClientWindowSize() {
        clientSizeSettled.stop();
        if( !wrappedWindow )
            return;
        /* Resize the real client window to have the right size */
        var size = Qt.size(cardView.defaultWindowWidth, cardView.defaultWindowHeight);
        if( cardWrapperItem.windowState !== WindowState.Carded ) {
            var open = cardWrapperItem.windowState === WindowState.Fullscreen ? fullscreenSize : maximizedSize;
            size = open.width > 0 && open.height > 0 ? open
                                                     : Qt.size(cardWrapperItem.width, cardWrapperItem.height);
        }
        wrappedWindow.changeSize(size);
    }

    //! As syncClientWindowSize, once the size has stopped changing: the cards
    //! area changes height over several frames when the notification bar
    //! slides in or out, and each size told makes the client lay out again.
    function syncClientWindowSizeLater() {
        clientSizeSettled.restart();
    }
    Timer {
        id: clientSizeSettled
        interval: 100
        onTriggered: cardWrapperItem.syncClientWindowSize()
    }

    function loseFocus() {
        cardWrapperItem.focus = false;
    }

    function takeFocus() {
        // Give the focus to this FocusScope
        cardWrapperItem.focus = true;

        if( wrappedWindow )
            wrappedWindow.takeFocus();
    }

    function destroyIfNeeded() {
        if( !cardWrapperItem.parent && !cardWrapperItem.wrappedWindow ) {
             // we are all alone, commit suicide
             cardWrapperItem.destroy();
        }
    }

    onParentChanged: destroyIfNeeded();
    onWrappedWindowChanged: destroyIfNeeded();
}
