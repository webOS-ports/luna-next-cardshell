import QtQuick 2.12
import QtQml 2.15
import LunaNext.Common 0.1

import "../AppTweaks"

Item {
    id: swipeableRoot
    property Component cardComponent
    property alias interactive: flickableArea.interactive
    property alias cardItem: cardLoader.item
    //! How far the card is pulled down before it opens when let go: a
    //! quarter of the card view's height, so about a quarter of the screen.
    //! On LunaSysMgr a card dragged down into the gesture area went back into
    //! place and was opened; there was no downward throw (webOS 2.2.4).
    readonly property real openDistance: swipeableRoot.height * 0.25

    signal requestDestruction()
    signal requestOpen()


    /*
     * Always a little wider than the card, and never seen or touched.
     *
     * Qt Quick skips an item for a press outside it when it has found all its
     * children inside it, and remembers that. When the Flickable below grows
     * past the card, Qt rechecks only the card, which then fits its group as
     * it did, and stops there: the group kept "all inside", and every press
     * outside the carded width went past the maximized window (Qt 6.12, after
     * the card was pressed while carded, as when opening it from the card
     * view). With this the card and its group never count as holding all
     * their children, so they are always looked into.
     */
    Item {
        x: -1
        width: swipeableRoot.width + 2
        height: 1
        Item {}
    }

    Flickable {
        id: flickableArea

        /*
         * As wide as what it holds, whenever that is wider than the card.
         *
         * A maximized window grows past the card's width and is centred, so it
         * draws across the whole screen -- but a Flickable only delivers a
         * press within its own bounds, which left everything outside a centred
         * column the width of a card untouchable. Kept centred on the card, so
         * the list positions its delegates exactly as before; while the window
         * is carded this is the card's own width and nothing changes.
         */
        readonly property real widthOfContent:
            cardLoader.item ? Math.max(swipeableRoot.width, cardLoader.item.width)
                            : swipeableRoot.width

        width: widthOfContent
        x: (swipeableRoot.width - width) / 2
        height: swipeableRoot.height

        flickableDirection: Flickable.VerticalFlick
        interactive: true
        boundsBehavior: Flickable.DragOverBounds
        contentHeight: swipeableRoot.height
        // Put confortable margins on top and bottom of card to enable flicking
        topMargin: swipeableRoot.height
        bottomMargin: swipeableRoot.height

        Item {
            width: flickableArea.width
            height: swipeableRoot.height

            Loader {
                id: cardLoader
                anchors.horizontalCenter: parent.horizontalCenter
                sourceComponent: swipeableRoot.cardComponent
            }

            // How far up the finger has come since it went down, for the
            // flick that throws a card away. Over the card, as the card's
            // MouseArea takes the press, and only passive, so the press goes
            // on to it and the Flickable; in scene coordinates, as this moves.
            Item {
                anchors.fill: parent
                PointHandler {
                    id: finger
                    property real distanceUp: 0
                    onActiveChanged: if( active ) distanceUp = 0
                    onPointChanged: if( active ) distanceUp = point.scenePressPosition.y - point.scenePosition.y
                }
            }
        }

        // Back into its place when it is not thrown away: 200 ms, easing
        // out, as LunaSysMgr slid it back (slideAllGroups, the same in webOS
        // 2.2.4 and LunaCE).
        Behavior on contentY {
            NumberAnimation { duration: AppTweaks.disableAnimations ? 0 : 200; easing.type: Easing.OutCubic }
        }
        // When nothing special is happening, always have the card centered
        Binding {
            when: !flickableArea.moving && !swipeoutCard.triggered
            target: flickableArea
            property: "contentY"
            value: 0
            restoreMode: Binding.RestoreBinding
        }
        // On resize (device rotation), the Flickable's bounds fixup can move
        // contentY away from 0 while contentHeight/margins still hold their old
        // values; the Binding above won't re-assert since its value didn't change.
        // Defer the reset until after the whole binding cascade has settled.
        function resetCardPosition() {
            if (!moving && !swipeoutCard.triggered) contentY = 0;
        }
        onHeightChanged: Qt.callLater(resetCardPosition)

        // handling of card swipe-out, either by drag or by flick: off the
        // screen the way it was thrown, in 300 ms easing out, as LunaSysMgr
        // threw a card away (cardDeleteDuration, OutCubic).
        NumberAnimation {
            id: swipeoutCard
            target: flickableArea
            property: "contentY"
            duration: AppTweaks.disableAnimations ? 0 : 300
            easing.type: Easing.OutCubic
            onStopped: requestDestruction(); // delete card

            property bool triggered: false

            function swipeOut() {
                triggered = true;
                to = flickableArea.contentY < 0 ? -swipeableRoot.height : swipeableRoot.height;
                start();
            }
        }

        onDraggingChanged: {
            if(!dragging && !swipeoutCard.running) {
                if(contentY>(swipeableRoot.height*0.5))
                {
                    swipeoutCard.swipeOut();
                }
                else if(contentY<-swipeableRoot.openDistance)
                {
                    swipeableRoot.requestOpen();
                }
            }
        }
        // Thrown away by a flick up that has come more than 50 px, faster
        // than 500 px/s and than 55000/distance px/s, so a short flick has
        // to be quicker than a long one, as LunaSysMgr did it, in webOS 2.2.4
        // and LunaCE (CardWindowManager::handleFlickGestureMinimized). In
        // Pre3 pixels, scaled as CardWindowDelegate scales the shadow. The
        // distance is the finger's from where it went down, as LunaSysMgr
        // measured it: the card only starts to follow past the drag
        // threshold. Any other flick puts the card back.
        readonly property real pre3Px: Units.gu(1) / 10
        function throwsCard(distance, speed) {
            return distance > 50 * pre3Px && speed > 500 * pre3Px
                && speed * distance > 55000 * pre3Px * pre3Px;
        }
        onFlickingChanged: {
            if(flicking && !swipeoutCard.running) {
                if(throwsCard(finger.distanceUp, verticalVelocity))
                {
                    swipeoutCard.swipeOut();
                }
                else
                {
                    contentY = 0;
                }
            }
        }
    }
}
