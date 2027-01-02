import QtQuick 2.0
import QtQml.Models 2.2

import LunaNext.Common 0.1
import WebOSCompositorBase 1.0

import "../Utils"
import "../AppTweaks"
import "../WindowStateStub.js" as WindowState

Item {
    id: cardGroupDelegateItem

    height: cardGroupListViewInstance.height
    // One card wide to the list, every group, the card the group is laid
    // out around in its middle: the list keeps that card in the middle of
    // the screen, with a range that never changes. Wide as the fan was, the
    // range followed the middle group's width, took in the group beside it
    // and made that one current, and back (a binding loop on
    // currentGroupWidth). The cards reach past either side by reachLeft and
    // reachRight, and the groups beside move out of their way by that much
    // (groupShift), as LunaSysMgr kept the gap between the cards of two
    // groups (m_leftWidth/m_rightWidth).
    width: cardGroupListViewInstance.cardWindowWidth

    //! How far this group is drawn off its place in the list, to make room
    //! for the groups between it and the middle one (CardGroupListView.
    //! groupShift), sliding with them as LunaSysMgr slid all the groups
    //! (slideAllGroups, 300 ms OutQuart)
    property real groupShift: 0
    Behavior on groupShift { NumberAnimation { duration: AppTweaks.disableAnimations ? 0 : 300; easing.type: Easing.OutQuart } }
    //! How far this group still is from its new place after another one was
    //! closed (CardGroupListView's removeDisplaced)
    property real closeUpShift: 0
    //! Keeps a new card's group in the middle while the list slides to it
    //! (CardGroupListView.newGroup)
    property real newCardShift: 0
    transform: Translate { x: cardGroupDelegateItem.groupShift + cardGroupDelegateItem.closeUpShift
                               + cardGroupDelegateItem.newCardShift }

    //! The pinch's spread, as a share of a card: widens the fan past its own
    //! step (CardGroupListView's PinchArea), LuneOS's own
    property real cardSpread: 0.1
    //! The middle group in the card view: its cards fan out
    property bool fanned: false
    //! This group's index in the list
    property int groupIndex: -1
    //! Where a phone's fan of five or more was scrolled to (CardGroupModel)
    property real fanPosition: -1
    readonly property int cardCount: groupPathViewGroupCards.count
    //! The card position the fan is laid out around, maybe between two
    readonly property real fanAnchor: fan.anchor !== undefined ? fan.anchor : 0
    //! The middle group, in the card view or open
    property bool isCurrentGroup: false

    /*
     * Where each card is, as LunaSysMgr laid out a group (CardGroup::
     * calculateOpenedPositions; layout-animation.md in the audit): x from the
     * group's anchor, the card in the middle of the screen, y down, and the
     * angle, about the card's centre.
     *
     * The middle group fans out. On a phone, as on webOS 2.2.4, a card a
     * third of a card from the next, the anchor the second card (the middle
     * of two, the first of one, at most the fourth from the end of five or
     * more: clampCurrentPosition); past a card and 50 Pre3 pixels to the
     * right or 100 to the left of the anchor, a card is squeezed in to a
     * fifth of how far it goes. On a tablet, as on LunaCE's TouchPad, 0.35 of
     * that step (CardGroupingXDistanceFactor) and the anchor in the middle,
     * no squeeze. A card right of the anchor drops by a fifteenth of how far
     * it is along and turns by it: x / (scale * CardGroupRotFactor) degrees,
     * 30 on the Pre3, 90 on the TouchPad, whose windows were 480 and 1024
     * pixels wide. Other groups, and the middle one while a card is open,
     * are a pile: a card 10 Pre3 pixels from the next, straight
     * (CardGroup::animateClose).
     *
     * It was a card a tenth of a card from the next, left to right, turned
     * about their bottom by a degree each, the whole group centred.
     */
    //
    // Worked out after the change that asks for it, not bound: the group's
    // width lays the list out again, in the middle of a card moving between
    // groups (a binding loop on fan).
    property var fan: ({ "x": [], "y": [], "angle": [], "reachLeft": 0, "reachRight": 0 })
    readonly property string __fanInputs: [groupPathViewGroupCards.count, fanned, isCurrentGroup, activeCardIndex, fanPosition,
                                           cardSpread, cardGroupListViewInstance.cardWindowWidth,
                                           cardGroupListViewInstance.cardWindowHeight,
                                           cardGroupListViewInstance.width].join()
    // A timer of its own rather than Qt.callLater, which still ran for a
    // group gone in the meantime. 1 ms: on the device one of 0 never fired.
    on__FanInputsChanged: fanLayOut.restart()
    Timer { id: fanLayOut; interval: 1; onTriggered: cardGroupDelegateItem.__layOut() }
    Component.onCompleted: __layOut()
    function __layOut() {
        fan = __fan(groupPathViewGroupCards.count, fanned, activeCardIndex, fanPosition, cardSpread,
                    cardGroupListViewInstance.cardWindowWidth, cardGroupListViewInstance.cardWindowHeight,
                    cardGroupListViewInstance.width);
    }
    //! Where in this item the card in the middle of the screen is centred
    readonly property real anchorX: width / 2
    //! How far the cards reach past this item's left and right edges, at
    //! most to the screen's: a fan going past the edges goes under the next
    //! group there
    readonly property real reachLeft: fan.reachLeft !== undefined ? fan.reachLeft : 0
    readonly property real reachRight: fan.reachRight !== undefined ? fan.reachRight : 0

    readonly property real pre3Px: Units.gu(1) / 10

    //! The card position a fan of n is laid out around (clampCurrentPosition):
    //! on a phone the second card, the middle of two, and for five or more
    //! where it was scrolled to, else its current card, kept between the
    //! second and the fourth from the end; on a tablet always the middle.
    function anchorOf(n, active, pos) {
        if( Settings.tabletUi ) return (n - 1) / 2;
        if( n <= 1 ) return 0;
        if( n === 2 ) return 0.5;
        if( n <= 4 ) return 1;
        return Math.max(1, Math.min(n - 3, pos >= 0 ? pos : active));
    }

    function __fan(n, fanned, active, pos, spread, w, h, viewWidth) {
        var xs = [], ys = [], angles = [];
        var i, x;
        if( fanned ) {
            var tablet = Settings.tabletUi;
            var c = anchorOf(n, active, pos);
            // pinched, or the device's own
            var ownStep = cardGroupListViewInstance.fanStep * w;
            var step = spread > 0 ? spread * w : ownStep;
            var rOff = w * (1 + 50 / 480), lOff = -w * 100 / 480;
            var degreesPerWidth = tablet ? 1024 / 90 : 480 / 30;
            var squeezed = function(x) {
                if( !tablet ) {
                    if( x > rOff ) return (x + 4 * rOff) / 5;
                    if( x < lOff ) return (x + 4 * lOff) / 5;
                }
                return x;
            };
            for( i = 0; i < n; ++i ) {
                xs.push(squeezed((i - c) * step));
                // A pinch moves the cards across only: the drop and the
                // tilt stay those of the device's own fan (taken from the
                // pinched place, the cards went down as they spread).
                x = squeezed((i - c) * ownStep);
                ys.push(x > 0 ? x / 15 : 0);
                angles.push(w > 0 ? x / w * degreesPerWidth : 0);
            }
        }
        else {
            for( i = 0; i < n; ++i ) {
                xs.push(i * 10 * pre3Px);
                ys.push(0);
                angles.push(0);
            }
        }
        var left = -w / 2, right = w / 2;
        for( i = 0; i < n; ++i ) {
            var r = angles[i] * Math.PI / 180;
            var half = (w * Math.abs(Math.cos(r)) + h * Math.abs(Math.sin(r))) / 2;
            left = Math.min(left, xs[i] - half);
            right = Math.max(right, xs[i] + half);
        }
        var most = Math.max(0, viewWidth / 2 - w / 2);
        return { "x": xs, "y": ys, "angle": angles, "anchor": fanned ? c : 0,
                 "reachLeft": Math.min(most, -left - w / 2), "reachRight": Math.min(most, right - w / 2) };
    }

    //! Where card i's centre is, across this item
    //! A tap on card i of a phone's fan of five or more opens it only near
    //! where the fan is laid out around; further off the fan scrolls three
    //! cards towards it instead, as on webOS 2.2.4 (CardGroup::
    //! shouldMaximizeOrScroll). Returns whether it scrolled.
    function scrollsInsteadOfOpening(i) {
        var n = cardCount;
        if( Settings.tabletUi || !fanned || n < 5 ) return false;
        var p = fanAnchor, to;
        if( p > n - 4 && i < n - 4 ) to = p - 3;
        else if( i > p + 2 ) to = p + 3;
        else if( i < p - 1 ) to = p - 3;
        else return false;
        cardGroupListViewInstance.setFanPosition(groupIndex, Math.max(1, Math.min(n - 3, to)));
        return true;
    }

    function cardCentreX(i) {
        return fan.x[i] !== undefined ? fan.x[i] + anchorX : anchorX;
    }

    property Item cardGroupListViewInstance

    property CardGroupModel cardGroupModel
    property ListModel groupModel
    property bool delegateIsCurrent
    //! The group's own current card
    property int activeCardIndex: -1

    property alias visualGroupDataModel: groupDataModel

    signal cardRemove(Item window);
    signal cardSelect(Item window);
    signal groupSelect();
    signal cardDragStart(Item window);
    signal cardDragStop();

    DelegateModel {
        id: groupDataModel

        model: groupModel
        delegate:
            SwipeableCard {
                id: slidingCardDelegate
                height: cardGroupListViewInstance.height
                width: cardGroupListViewInstance.cardWindowWidth

                z: isCarded ? 0 : 1

                // In its place in the fan (above); an open card at the anchor
                property real shiftX: (isCarded ? cardGroupDelegateItem.cardCentreX(index)
                                                : cardGroupDelegateItem.anchorX) - width / 2
                property real shiftY: isCarded && cardGroupDelegateItem.fan.y[index] !== undefined
                                      ? cardGroupDelegateItem.fan.y[index] : 0
                property real shiftAngle: isCarded && cardGroupDelegateItem.fan.angle[index] !== undefined
                                          ? cardGroupDelegateItem.fan.angle[index] : 0

                // Scaled and turned about the card's centre, then moved into
                // place. The delegate is as tall as the view, and a tablet's
                // cards sit above its middle (CardGroupListView.cardY), so its
                // own centre would pull a side group's cards down as they
                // shrink.
                readonly property real cardCentreY: cardGroupListViewInstance.cardY + cardGroupListViewInstance.cardWindowHeight/2
                transform: [
                    Scale {
                        origin.x: slidingCardDelegate.width/2
                        origin.y: slidingCardDelegate.cardCentreY
                        xScale: slidingCardDelegate.groupScale
                        yScale: slidingCardDelegate.groupScale
                    },
                    Rotation {
                        origin.x: slidingCardDelegate.width/2
                        origin.y: slidingCardDelegate.cardCentreY
                        angle: slidingCardDelegate.shiftAngle
                    },
                    Translate {
                        x: slidingCardDelegate.shiftX
                        y: slidingCardDelegate.shiftY
                    }
                ]

                // The middle group's cards spread out in 200 ms OutCubic
                // (slideAllGroups' animateOpen(200, OutCubic)); a group's
                // cards close up into a pile in 300 ms OutQuart
                // (animateClose, at cardSlide's 300 ms OutQuart); around a
                // held card they move in 350 ms OutCubic (cardShuffleReorder
                // on 2.2.4). All as LunaSysMgr.
                //! Laid out: from here on it moves when its place changes. Its
                //! group has no width yet as it is made and is not the current
                //! one, and a new card slid from there, at a side card's size:
                //! its corner came up at the side of the screen.
                property bool placed: false
                Timer { interval: 50; running: true; onTriggered: slidingCardDelegate.placed = true }

                readonly property bool shiftOpens: cardGroupListViewInstance.draggedWindow || cardGroupDelegateItem.fanned
                readonly property int shiftDuration: AppTweaks.disableAnimations ? 0
                                                   : cardGroupListViewInstance.draggedWindow ? 350
                                                   : cardGroupDelegateItem.fanned ? 200 : 300
                readonly property int shiftEasing: shiftOpens ? Easing.OutCubic : Easing.OutQuart
                Behavior on shiftAngle { enabled: slidingCardDelegate.placed; NumberAnimation { duration: slidingCardDelegate.shiftDuration; easing.type: slidingCardDelegate.shiftEasing } }
                Behavior on shiftX { enabled: slidingCardDelegate.placed; NumberAnimation { duration: slidingCardDelegate.shiftDuration; easing.type: slidingCardDelegate.shiftEasing } }
                Behavior on shiftY { enabled: slidingCardDelegate.placed; NumberAnimation { duration: slidingCardDelegate.shiftDuration; easing.type: slidingCardDelegate.shiftEasing } }

                property bool isCurrentItem: cardGroupDelegateItem.delegateIsCurrent
                property bool isCarded: !!windowUserData && windowUserData.windowState === WindowState.Carded
                // A binding: the card's wrapper is made when the surface is
                // mapped, which can come after the card is in the model.
                // window goes null with its window, and so does this.
                // A surface's userData is a plain property the card view puts
                // on it, which tells no-one when it is set: wrapperCount is
                // what does (a loading card's slot is handed the window before
                // the window is wrapped; seen on brax3).
                property CardWindowWrapper windowUserData: {
                    cardGroupListViewInstance.wrapperCount;
                    return (window && window.userData) || null;
                }

                property real groupScale: slidingCardDelegate.isCurrentItem ? 1.0 : cardGroupListViewInstance.sideGroupScale
                // Along with the slide of the groups, as LunaSysMgr scaled them.
                // Not as the card is made: a new group is the current one a
                // moment after it is created, and an application's card would
                // have shrunk to a side group's size as it took the loading
                // card's place, and grown back as it opened.
                property bool __groupScaleAnimates: false
                Behavior on groupScale {
                    enabled: slidingCardDelegate.__groupScaleAnimates
                    NumberAnimation { duration: AppTweaks.disableAnimations ? 0 : 300; easing.type: Easing.OutQuart }
                }

                interactive: isCurrentItem &&
                             !!windowUserData && !windowUserData.Drag.active &&
                             isCarded && !windowUserData.loadingCard && !cardGroupListViewInstance.fanDragging

                onRequestDestruction: {
                    // remove window
                    cardGroupDelegateItem.cardRemove(window);
                }
                // The card pulled down is the one opened, wherever it is in
                // its group.
                onRequestOpen: cardGroupDelegateItem.cardSelect(window)

                cardComponent: CardWindowDelegate {
                    id: cardDelegateContainer

                    windowUserData: slidingCardDelegate.windowUserData

                    cardHeight: cardGroupListViewInstance.cardWindowHeight
                    cardWidth: cardGroupListViewInstance.cardWindowWidth
                    cardY: cardGroupListViewInstance.cardY
                    maximizedY: cardGroupListViewInstance.maximizedCardTopMargin
                    maximizedHeight: cardGroupListViewInstance.height - cardGroupListViewInstance.maximizedCardTopMargin
                    fullscreenY: 0
                    fullscreenHeight: cardGroupListViewInstance.height
                    fullWidth: cardGroupListViewInstance.width

                    // No shadows under the launcher, as LunaSysMgr turned
                    // them off while it was up (slotLauncherVisible), in
                    // webOS 2.2.4 and LunaCE.
                    shadowShown: !cardGroupListViewInstance.launcherShown
                    // On a tablet every card but the active one is dimmed,
                    // as on LunaCE (SystemUiController, CardWindow::setDimm);
                    // webOS 2.2.4 dimmed none.
                    dimmed: Settings.tabletUi &&
                            !(slidingCardDelegate.isCurrentItem && index === cardGroupDelegateItem.activeCardIndex)

                    Connections {
                        target: windowUserData
                        function onClicked() {
                            // A card of the group in the middle opens; one of
                            // a group beside it brings that group to the
                            // middle, as LunaSysMgr did (CardWindowManager::
                            // handleTapGestureMinimized).
                            if( isCurrentItem ) {
                                if( !cardGroupDelegateItem.scrollsInsteadOfOpening(index) )
                                    cardGroupDelegateItem.cardSelect(window);
                            }
                            else {
                                cardGroupDelegateItem.groupSelect();
                            }
                        }
                        function onStartDrag() {
                            console.log("startDrag with window " + window);
                            cardGroupDelegateItem.cardDragStart(window);
                        }
                        function onStopDrag() {
                            cardGroupDelegateItem.cardDragStop();
                        }
                    }
                }

                Component.onDestruction: {
                    console.log("Delegate " + slidingCardDelegate + " is being destroyed for window " + window);
                }

                Component.onCompleted: {
                    console.log("Delegate " + slidingCardDelegate + " instantiated for window " + window);
                    // The card can be gone again by the time this runs
                    Qt.callLater(function() { if (slidingCardDelegate) slidingCardDelegate.__groupScaleAnimates = true; });
                }
            }
    }

    function cardAt(x,y) {
        return cardGroupDelegateItem.childAt(x, y);
    }

    //! Where card held, of this group, goes with its middle at x: in the
    //! place of the first card to its left whose middle x is left of, or of
    //! the last card to its right whose middle x is past, as LunaSysMgr's
    //! CardGroup::moveActiveCard (2.2.4, LunaCE). Counted as
    //! CardGroupModel.moveWindow() counts. The place under the finger, which
    //! a fan's cards cover several deep, never changed in a fan.
    function slotFor(held, x) {
        var count = groupModel ? groupModel.count : 0;
        var i;
        for( i = 0; i < held; ++i )
            if( x < cardCentreX(i) ) return i;
        for( i = count - 1; i > held; --i )
            if( x > cardCentreX(i) ) return i + 1;
        return held;
    }

    Repeater {
        id: groupPathViewGroupCards
        model: groupDataModel
    }
}
