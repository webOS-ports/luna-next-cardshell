/*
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

import LunaNext.Common 0.1
import WebOSCompositorBase 1.0

import "../Utils"
import "../AppTweaks"

Item {
    id: cardDelegateContainer

    // this is the window model wrapping the window
    property CardWindowWrapper windowUserData
    property bool anchorWindowUserData: !!windowUserData && !windowUserData.Drag.active

    // this defines the sizes the card should have, depending on the state of the window
    property real cardHeight
    property real cardWidth
    property real cardY
    property real fullWidth
    property real maximizedY
    property real maximizedHeight
    property real fullscreenY
    property real fullscreenHeight

    property bool isCurrentCard
    //! The card's shadow is drawn
    property bool shadowShown: true
    //! At 0.8 brightness, faded in and out in 300 ms easing out, as LunaCE
    //! dimmed every card but the active one (CardWindow::setDimm)
    property bool dimmed: false

    property real cornerRadius: 20
    // LunaSysMgr opened a card in 300 ms OutQuart and put it back in the
    // stack in 200 ms OutCubic, the same in webOS 2.2.4 and LunaCE
    // (cardMaximizeDuration; slideAllGroups' animateOpen(200, OutCubic)).
    property real openDuration: AppTweaks.disableAnimations ? 0 : 300
    property real closeDuration: AppTweaks.disableAnimations ? 0 : 200

    /* Advertise the wrapped window that the screen size has changed, once
     * it has stopped changing. */
    onMaximizedHeightChanged: if( windowUserData ) windowUserData.syncClientWindowSizeLater();
    onFullscreenHeightChanged:  if( windowUserData ) windowUserData.syncClientWindowSizeLater();
    onFullWidthChanged: if( windowUserData ) windowUserData.syncClientWindowSizeLater();

    Binding {
        target: cardDelegateContainer.windowUserData
        property: "maximizedSize"
        value: Qt.size(cardDelegateContainer.fullWidth, cardDelegateContainer.maximizedHeight)
    }
    Binding {
        target: cardDelegateContainer.windowUserData
        property: "fullscreenSize"
        value: Qt.size(cardDelegateContainer.fullWidth, cardDelegateContainer.fullscreenHeight)
    }
    Binding {
        target: cardDelegateContainer.windowUserData
        property: "resizing"
        value: toCardAnimation.running || toMaximizeAnimation.running || toFullscreenAnimation.running
    }

    Component.onCompleted: {
        y = Qt.binding( function() { return cardY; } );
        height = Qt.binding( function() { return cardHeight; } );
        width = Qt.binding( function() { return cardWidth; } );
    }

    onAnchorWindowUserDataChanged: {
        if( anchorWindowUserData ) {
            // Let go of after a drag, it is still where the finger left it:
            // it slides back from there, 300 ms easing out, with its shadow,
            // as LunaSysMgr slid it (handleMouseReleaseReorder, then
            // slideAllGroups at cardSlideDuration, OutQuart), in webOS 2.2.4
            // and LunaCE. It jumped.
            //
            // Only from the dragged card's layer (CardGroupListView). A new
            // window's wrapper comes from wherever the card view made it,
            // and slid in from there over the start of its opening: on a
            // first launch the app's card left the loading card's place and
            // came back up from the bottom of the screen, or from the left.
            var dragged = !!windowUserData.parent && windowUserData.parent !== cardWindowWrapper
                          && windowUserData.parent.objectName === "draggedCardLayer";
            var from = dragged ? windowUserData.mapToItem(cardDelegateContainer, 0, 0) : null;

            windowUserData.parent = cardWindowWrapper;
            windowUserData.anchors.fill = cardWindowWrapper;
            windowUserData.visible = true;

            if( from && !AppTweaks.disableAnimations ) {
                dropSlide.stop();
                letGoAt.x = from.x;
                letGoAt.y = from.y;
                dropSlide.start();
            }
        }
    }

    // On the shadow and the slot rather than on this item, whose transform
    // is the loading card's (CardLoading).
    QtObject {
        id: letGoAt
        property real x: 0
        property real y: 0
    }
    ParallelAnimation {
        id: dropSlide
        NumberAnimation { target: letGoAt; property: "x"; to: 0; duration: 300; easing.type: Easing.OutQuart }
        NumberAnimation { target: letGoAt; property: "y"; to: 0; duration: 300; easing.type: Easing.OutQuart }
    }

    Connections {
        target: windowUserData
        function onStateChanged() {
            if( windowUserData.state === "card" ) {
                toMaximizeAnimation.stop();
                toFullscreenAnimation.stop();
                toCardAnimation.start();
            }
            else if( windowUserData.state === "maximized" ) {
                toCardAnimation.stop();
                toFullscreenAnimation.stop();
                toMaximizeAnimation.start();
            }
            else if( windowUserData.state === "fullscreen" ) {
                toCardAnimation.stop();
                toMaximizeAnimation.stop();
                toFullscreenAnimation.start();
            }
        }
    }

    SequentialAnimation {
        id: toCardAnimation
        running: false

        PropertyAction { targets: [windowUserData]; property: "useShaderCorner"; value: true }
        PropertyAction { targets: [cardShadow]; property: "visible"; value: true }
        ParallelAnimation {
            PropertyAnimation { target: cardDelegateContainer; property: "y"; to: cardY; duration: closeDuration; easing.type: Easing.OutCubic }
            PropertyAnimation { target: cardDelegateContainer; property: "height"; to: cardHeight; duration: closeDuration; easing.type: Easing.OutCubic }
            PropertyAnimation { target: cardDelegateContainer; property: "width"; to: cardWidth; duration: closeDuration; easing.type: Easing.OutCubic }
        }
        onStopped: {
            // set bindings properly
            y = Qt.binding( function() { return cardY; } );
            height = Qt.binding( function() { return cardHeight; } );
            width = Qt.binding( function() { return cardWidth; } );
            windowUserData.syncClientWindowSize();
        }
    }
    SequentialAnimation {
        id: toMaximizeAnimation
        running: false
        ParallelAnimation {
            PropertyAnimation { target: cardDelegateContainer; property: "y"; to: maximizedY; duration: openDuration; easing.type: Easing.OutQuart }
            PropertyAnimation { target: cardDelegateContainer; property: "height"; to: maximizedHeight; duration: openDuration; easing.type: Easing.OutQuart }
            PropertyAnimation { target: cardDelegateContainer; property: "width"; to: fullWidth; duration: openDuration; easing.type: Easing.OutQuart }
        }
        PropertyAction { targets: [cardShadow]; property: "visible"; value: false }
        PropertyAction { targets: [windowUserData]; property: "useShaderCorner"; value: false }
        onStopped: {
            // set bindings properly
            y = Qt.binding( function() { return maximizedY; } );
            height = Qt.binding( function() { return maximizedHeight; } );
            width = Qt.binding( function() { return fullWidth; } );
            windowUserData.syncClientWindowSize();
        }
    }
    SequentialAnimation {
        id: toFullscreenAnimation
        running: false
        // One move, as a maximize: LunaSysMgr only gave it the screen's bounds.
        ParallelAnimation {
            PropertyAnimation { target: cardDelegateContainer; property: "y"; to: fullscreenY; duration: openDuration; easing.type: Easing.OutQuart }
            PropertyAnimation { target: cardDelegateContainer; property: "height"; to: fullscreenHeight; duration: openDuration; easing.type: Easing.OutQuart }
            PropertyAnimation { target: cardDelegateContainer; property: "width"; to: fullWidth; duration: openDuration; easing.type: Easing.OutQuart }
        }
        PropertyAction { targets: [cardShadow]; property: "visible"; value: false }
        PropertyAction { targets: [windowUserData]; property: "useShaderCorner"; value: false }
        onStopped: {
            // set bindings properly
            y = Qt.binding( function() { return fullscreenY; } );
            height = Qt.binding( function() { return fullscreenHeight; } );
            width = Qt.binding( function() { return fullWidth; } );
            windowUserData.syncClientWindowSize();
        }
    }

    Behavior on scale  { NumberAnimation { duration: 100 } }

    // A card on its way into the stack from below the screen (CardLoading).
    transform: Translate {
        y: cardDelegateContainer.windowUserData
           ? cardDelegateContainer.windowUserData.loadingOffset * (cardDelegateContainer.fullscreenHeight - cardDelegateContainer.cardY)
           : 0
    }


    BorderImage {
        id: cardShadow
        transform: Translate { x: letGoAt.x; y: letGoAt.y }
        objectName: "cardShadow"
        source: Qt.resolvedUrl("../images/card-shadow-tile.png");

        // As LunaSysMgr's CardDropShadowEffect: the tile cut in halves, around
        // the window grown by 20 px on each side and moved 5 px down, in window
        // pixels at a grid unit of 10. It was drawn on the card, so it shrinks
        // with it, as the card's corners do.
        readonly property real tileScale: cardDelegateContainer.fullWidth > 0 && cardWindowWrapper.width > 0
                                          ? Units.gu(1) / 10 * cardWindowWrapper.width / cardDelegateContainer.fullWidth : 1
        width: cardWindowWrapper.width / tileScale + 2*20
        height: cardWindowWrapper.height / tileScale + 2*20
        x: (cardWindowWrapper.width - width) / 2
        y: (cardWindowWrapper.height - height) / 2 + 5 * tileScale
        scale: tileScale
        // Only under the card it belongs to: not while the card is being
        // dragged elsewhere, nor before its window is there.
        opacity: cardDelegateContainer.anchorWindowUserData && cardDelegateContainer.shadowShown ? 1 : 0

        border { left: 43; top: 43; right: 43; bottom: 43 }
        horizontalTileMode: BorderImage.Stretch
        verticalTileMode: BorderImage.Stretch
    }

    Item {
        id: cardWindowWrapper
        objectName: "cardSlot"
        transform: Translate { x: letGoAt.x; y: letGoAt.y }

        anchors.fill: parent

        Component.onCompleted: {
            if( anchorWindowUserData ) {
                windowUserData.parent = cardWindowWrapper;
                windowUserData.anchors.fill = cardWindowWrapper;
                windowUserData.visible = true;
            }
        }
        // Over the window: black at 0.2 takes it to 0.8 brightness. With
        // the card's own corners, and only while the card is in its place.
        Rectangle {
            objectName: "cardDim"
            anchors.fill: parent
            z: 1
            color: "black"
            radius: cardDelegateContainer.windowUserData ? cardDelegateContainer.windowUserData.cornerRadius : 0
            antialiasing: true
            visible: cardDelegateContainer.anchorWindowUserData && opacity > 0
            opacity: cardDelegateContainer.dimmed ? 0.2 : 0
            Behavior on opacity {
                NumberAnimation { duration: AppTweaks.disableAnimations ? 0 : 300; easing.type: Easing.OutCubic }
            }
        }

        Component.onDestruction: {
            if( windowUserData && windowUserData.parent === cardWindowWrapper )
            {
                windowUserData.parent = null;
                windowUserData.visible = false;
                windowUserData.anchors.fill = undefined;
            }
        }
    }
}
