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

import QtQuick 2.12
import QtQml.Models 2.2

import LunaNext.Common 0.1
import WebOSCompositorBase 1.0
import LuneOS.Components 1.0

import "../Utils"
import "../AppTweaks"

Item {
    id: cardGroupListViewItem

    property bool enableDragnDrop: true

    //! The groups, for the card view and the tests
    readonly property alias cardGroupModel: listCardGroupsModel
    readonly property alias listView: internalListView

    property real maximizedCardTopMargin;

    //! A card's size, as a share of the view, before any pinch: 0.5145 on
    //! LunaCE's TouchPad (kActiveScale, from the positive space and
    //! ActiveCardWindowRatio). A phone works it out the same way from its
    //! own screen with the Pre3's ratio (0.659, its luna.conf), as Lunacy
    //! does: the space under the status bar, less the 48 px kept for Just
    //! Type, times the ratio, over the space. That is the 0.617 webOS 2.2.4
    //! had on the Pre3 itself, and it was a fixed 0.617 everywhere.
    readonly property real __cardArea: height - maximizedCardTopMargin
    function __cardScaleFor(ratio, fallback) {
        return __cardArea > Units.gu(4.8) ? (__cardArea - Units.gu(4.8)) * ratio / __cardArea : fallback;
    }
    property real cardScale: Settings.tabletUi ? 0.5145 : __cardScaleFor(0.659, 0.617)
    property real cardWindowWidth: width*cardScale
    //! The card is the maximized window, under the status bar, scaled down
    //! (LunaCE kActiveScale applies to the positive space), so it keeps the
    //! window's proportions; a phone's too (Lunacy).
    property real cardWindowHeight: (height - maximizedCardTopMargin) * cardScale
    /*!
     * Where a card's top sits in card view. A tablet places the middle of its
     * groups as LunaCE does (CardWindowManager, CardGroup): under the status
     * bar, 48 px kept for the Just Type field, then 40% of the way down the
     * rest - y 352 on the TouchPad, well above the middle of the screen. A
     * phone too, as Lunacy places them: it used to centre them, and the
     * Just Type field above them then sat far from the cards.
     */
    readonly property real cardY: Math.round(maximizedCardTopMargin + Units.gu(4.8)
                                             + (height - maximizedCardTopMargin - Units.gu(4.8)) * 0.40 - cardWindowHeight / 2)

    property bool interactiveList: true
    //! A quick launch is up (the tablets' wave, which a finger can start
    //! with a swipe across the cards): the cards stop where they are, and go
    //! back to the group they were at when the finger took them along
    property bool quickLaunchUp: false
    onQuickLaunchUpChanged: {
        if (quickLaunchUp && internalListView.indexAtDrag >= 0)
            Qt.callLater(function() {
                var i = internalListView.indexAtDrag;
                if (i < 0 || i >= internalListView.count)
                    return;
                // where that group rests, and there in 200 ms OutCubic: a
                // list that is not interactive does not snap back itself
                var from = internalListView.contentX;
                internalListView.currentIndex = i;
                internalListView.positionViewAtIndex(i, ListView.SnapPosition);
                var to = internalListView.contentX;
                internalListView.contentX = from;
                backToRest.to = to;
                backToRest.restart();
            });
    }
    NumberAnimation {
        id: backToRest
        target: internalListView
        property: "contentX"
        duration: 200
        easing.type: Easing.OutCubic
        onStopped: internalListView.indexAtDrag = -1
    }
    //! A card is loading: LunaSysMgr took every press on the card view then
    //! and did nothing with it (PreparingState, LoadingState).
    property bool loadingCardShown: false
    //! Goes up whenever a window gets or loses its wrapper (CardView), which
    //! its surface does not announce.
    property int wrapperCount: 0
    //! The launcher is up over the card view: the cards drop their shadows
    property bool launcherShown: false
    //! A group beside the middle one is drawn a little smaller: 0.4677
    //! against 0.5145 on the TouchPad (kNonActiveScale), and on a phone the
    //! Pre3's NonActiveCardWindowRatio against its active one, 0.61 against
    //! 0.659 (0.571 against 0.617 on the Pre3). It was 0.95.
    readonly property real sideGroupScale: Settings.tabletUi ? 0.4677 / 0.5145 : 0.61 / 0.659
    //! The gap between the cards of two groups as they are drawn: 10 px on
    //! webOS 2.2.4 (hard-coded in layoutGroups and slideAllGroups), 30 on
    //! LunaCE's TouchPad (GapBetweenCardGroups), in Pre3 and TouchPad pixels,
    //! scaled as the cards' shadows are. It was gu(2).
    readonly property real groupGap: (Settings.tabletUi ? 30 : 10) * Units.gu(1) / 10
    //! The step between the cards of a fanned group, in card widths, before
    //! any pinch: a third of a card on webOS 2.2.4, 0.35 of that on LunaCE's
    //! TouchPad (CardGroup::calculateOpenedPositions)
    readonly property real fanStep: Settings.tabletUi ? 0.35 / 3 : 1 / 3
    //! Widest a pinch spreads a group, in card widths
    readonly property real widestFanStep: 0.6

    //! Closest a pinch brings a group's cards, in card widths
    readonly property real closestFanStep: 0.1

    //! The spread a pinch that started on a group spread by startRatio (0:
    //! the device's own step) has reached at scale: from the step in use, so
    //! the cards follow the fingers at once, either way.
    function pinchedSpread(startRatio, scale) {
        var from = startRatio > 0 ? startRatio : fanStep;
        return Math.max(closestFanStep, Math.min(widestFanStep, from * scale));
    }

    ///////// Scrolling inside a group //////////
    //
    // On a phone a group of five cards or more scrolls inside itself, as on
    // webOS 2.2.4: a horizontal drag moves the card the fan is laid out
    // around, a position for each third of the screen the finger goes
    // (CardGroup::adjustHorizontally, a third of a card window's own width),
    // between the second card and the fourth from the end. Once the fan is
    // at its end the drag moves the groups instead, for the rest of the
    // touch (handleMouseMoveMinimized, m_trackWithinGroup = !atEdge). A
    // flick while the fan is still being moved moves it on by the speed
    // over a thousand (CardGroup::flick), else one group. LunaCE never
    // scrolled a group (its clampCurrentPosition always centres), so a
    // tablet does not.
    //
    // The list does not take those drags then: fanScroll does, the groups'
    // part too.

    //! The middle group scrolls inside itself
    //! Not under the launcher: its pages do not take a touch on its press,
    //! and this drag took their swipes. Not while the list itself moves: a
    //! drag from a smaller group made the big one the middle group half
    //! way, this came on, the list let go of the touch and stopped between
    //! the two, and the fan took the rest of the drag.
    readonly property bool fanScrolls: !Settings.tabletUi && isCardedViewActive && !draggedWindow && !launcherShown &&
                                       !internalListView.moving &&
                                       !!internalListView.currentItem && internalListView.currentItem.cardCount >= 5

    //! A drag is moving the middle group's fan, or the groups for it
    readonly property bool fanDragging: fanScroll.active

    //! A finger is moving the groups: the list's own drag, or the drag
    //! past a big fan's end. webOS 2.2.4 closed every group's fan into a
    //! pile on each move of such a drag (handleMouseMoveMinimized:
    //! animateClose, 300 ms OutQuart) and opened the middle group's once
    //! the finger let go (slideAllGroups: animateOpen, 200 ms OutCubic).
    //! Fanned as the current group, the group passing the middle spread out
    //! under the moving finger.
    readonly property bool stripTracked: internalListView.dragging
                                         || (fanScroll.active && fanScroll.locked && !fanScroll.inGroup)

    function setFanPosition(groupIndex, position) {
        if( groupIndex >= 0 && groupIndex < listCardGroupsModel.count )
            listCardGroupsModel.get(groupIndex).fanPosition = position;
    }

    //! Where the middle group's fan is now: from the model, not the fan as
    //! laid out, which follows a moment later (and two moves in that moment
    //! lost one)
    function __fanPositionNow() {
        var group = internalListView.currentItem;
        if( !group ) return 0;
        var stored = listCardGroupsModel.get(internalListView.currentIndex).fanPosition;
        return group.anchorOf(group.cardCount, group.activeCardIndex, stored !== undefined ? stored : -1);
    }

    //! The middle group's fan is at its end for a finger going dx that way
    //! (CardGroup::atEdge)
    function __fanAtEdge(dx) {
        var group = internalListView.currentItem;
        if( !group || group.cardCount <= 4 ) return true;
        var p = __fanPositionNow();
        return dx > 0 ? p <= 1 + 1e-6 : p >= group.cardCount - 3 - 1e-6;
    }

    //! Moves the middle group's fan for a finger gone dx
    function __scrollFan(dx) {
        var group = internalListView.currentItem;
        if( !group || internalListView.width <= 0 ) return;
        var p = __fanPositionNow() - dx / (internalListView.width / 3);
        setFanPosition(internalListView.currentIndex, Math.max(1, Math.min(group.cardCount - 3, p)));
    }

    //! Speed past which a let-go is a flick, in px/s: the Pre3's hidd
    //! flicked at about 283 Pre3 px/s (palm-gestures FINDINGS)
    readonly property real __flickSpeed: 283 * Units.gu(1) / 10

    //! How far fanScroll has the groups off where the list has them. The
    //! list itself does not move during that drag: set from here, its
    //! contentX made another group current as soon as the middle one left
    //! its range, the big fan collapsed and spread again, and the next
    //! move put it back (cards flickering in and out).
    property real stripOffset: 0

    function __fanDragEnded(inGroup, vx, startIndex) {
        var flick = Math.abs(vx) > __flickSpeed;
        if( inGroup ) {
            // vx in Pre3 pixels a second, as LunaSysMgr had it
            if( flick ) __scrollFan(vx / (Units.gu(1) / 10) / 1000 * (internalListView.width / 3));
            stripBack.restart();
            return;
        }
        var to = startIndex;
        if( flick ) {
            to = startIndex + (vx < 0 ? 1 : -1);
        }
        else {
            // the group nearest the middle of the screen, as LunaSysMgr took
            // it, where the groups are drawn (groupShift)
            to = __groupNearest(internalListView.contentX + internalListView.width / 2 - stripOffset, startIndex);
        }
        to = Math.max(0, Math.min(internalListView.count - 1, to));
        if( to !== internalListView.currentIndex ) {
            // The list goes to that group at once, and the offset takes up
            // the jump, so nothing moves; then the offset slides away.
            var before = internalListView.contentX;
            internalListView._toNewCard = true;
            internalListView.currentIndex = to;
            internalListView.forceLayout();
            internalListView._toNewCard = false;
            stripOffset += internalListView.contentX - before;
        }
        // to the group, 300 ms OutQuart, as LunaSysMgr slid all the groups
        // (slideAllGroups, cardSlideDuration)
        stripBack.restart();
    }

    //! The group drawn nearest x, across the list's content: its own place
    //! there and its groupShift
    function __groupNearest(x, otherwise) {
        var items = internalListView.contentItem.children, best = otherwise, bestDistance = Infinity;
        for( var k = 0; k < items.length; ++k ) {
            var item = items[k];
            if( item.groupIndex === undefined || item.groupIndex < 0 || !item.visible ) continue;
            var d = Math.abs(item.x + item.width / 2 + item.groupShift - x);
            if( d < bestDistance ) { bestDistance = d; best = item.groupIndex; }
        }
        return best;
    }

    //! How far group i is drawn off its place in the list, one card wide
    //! there, so that the cards of the groups between it and the middle one
    //! keep the gap between groups: the middle group's reach on that side,
    //! and that of the piles in between, a pile's cards 10 Pre3 pixels apart
    function groupShift(i) {
        var c = internalListView.currentIndex, middle = internalListView.currentItem;
        if( i === c || c < 0 || !middle ) return 0;
        var shift = 0, j;
        if( i > c ) {
            shift = middle.reachRight;
            for( j = c + 1; j < i; ++j ) shift += __pileReach(j);
        }
        else {
            shift = -middle.reachLeft;
            for( j = i; j < c; ++j ) shift -= __pileReach(j);
        }
        return shift;
    }
    function __pileReach(j) {
        var group = j >= 0 && j < listCardGroupsModel.count ? listCardGroupsModel.get(j) : null;
        var n = group && group.windowList ? group.windowList.count : 1;
        return Math.max(0, n - 1) * Units.gu(1);
    }

    NumberAnimation {
        id: stripBack
        target: cardGroupListViewItem; property: "stripOffset"; to: 0
        duration: AppTweaks.disableAnimations ? 0 : 300; easing.type: Easing.OutQuart
    }
    property bool isCardedViewActive: false

    signal cardRemove(Item window);
    signal cardSelect(Item window);
    signal cardDragStart(Item window);
    signal currentCardChanged();
    signal loadingCardReplaced(Item loadingCard, Item window);
    //! The window that took the place of a minimized loading card: it is
    //! not brought forward.
    property Item keepCarded: null

    focus: true
    Component.onCompleted: updateKeysForwardTo(false)

    Connections {
        target: AppTweaks
        function onDragNDropTweakValueChanged() {
            updateDragNDropTweak();
        }

        function updateDragNDropTweak()
        {
            if (AppTweaks.dragNDropTweakValue === true){
                console.log("INFO: Enabling Drag'n'Drop...");
                enableDragnDrop = true;
            }
            else {
                console.log("INFO: Disabling Drag'n'Drop...");
                enableDragnDrop = false;
            }
        }
    }

    DelegateModel {
        id: groupsDataModel

        model: CardGroupModel {
            id: listCardGroupsModel

            activeGroupIndex: internalListView.currentIndex

            onNewCardInserted: (group, index, newWindow) => {
                // A new card ends any drag, as on LunaSysMgr, and comes forward
                cardGroupListViewItem.cancelCardDrag();
                if( newWindow === cardGroupListViewItem.keepCarded ) {
                    cardGroupListViewItem.keepCarded = null;
                    return;
                }
                internalListView.delayedCardSelect(newWindow);
            }
            onGroupClosing: (group) => cardGroupListViewItem.__beforeClose(group)
            onGroupClosed: (group) => cardGroupListViewItem.__afterClose(group)
            onLoadingCardReplaced: (loadingCard, window) => cardGroupListViewItem.loadingCardReplaced(loadingCard, window)
            onCardRemoved: (window) => {
                updateKeysForwardTo(false);
                if( window === cardGroupListViewItem.draggedWindow )
                    cardGroupListViewItem.cancelCardDrag();
            }
        }

        delegate: CardGroupDelegate {
            id: cardGroupDelegateItem
            cardGroupListViewInstance: cardGroupListViewItem
            cardGroupModel: listCardGroupsModel
            groupModel: windowList
            activeCardIndex: model.currentCardInGroup
            cardSpread: {
                // Not ListView.isCurrentItem: read in here, while a removed
                // group's delegate is laid out on its way out, it re-ran this
                // binding from inside itself (a binding loop on cardSpread).
                if(index === internalListView.currentIndex) {
                    if(cardGroupListViewItem.isCardedViewActive) {
                        // fetch ratio from card group model; gone while the
                        // delegate of a removed group is torn down
                        return spreadRatio !== undefined ? spreadRatio : 0;
                    } else {
                        return 0; // current card is maximized or fullscreen
                    }
                } else {
                    return 0.05; // default spreading when group isn't the current one
                }
            }

            delegateIsCurrent: ListView.isCurrentItem
            // index, not ListView.isCurrentItem: see cardSpread
            isCurrentGroup: index === internalListView.currentIndex
            groupIndex: index
            fanPosition: model.fanPosition !== undefined ? model.fanPosition : -1
            // A new current card: the fan is laid out around it again
            onActiveCardIndexChanged: cardGroupListViewItem.setFanPosition(index, -1)
            fanned: isCurrentGroup && cardGroupListViewItem.isCardedViewActive && !cardGroupListViewItem.stripTracked
            groupShift: cardGroupListViewItem.groupShift(index)
            closeUpShift: cardGroupListViewItem.closeUpShift(index)

            y: 0
            z: ListView.isCurrentItem ? 1 : 0

            onCardSelect: (window) => {
                //listCardGroupsModel.setWindowInFront(window, index)
                cardGroupListViewItem.cardSelect(window);
            }
            onGroupSelect: internalListView.currentIndex = index
            onCardRemove: (window) => cardGroupListViewItem.throwAway(window)
            onCardDragStart: (window) => cardGroupListViewItem.startCardDrag(window)
            onCardDragStop: cardGroupListViewItem.endCardDrag()
        }
    }

    /* Pinch to spread cards */
    PinchArea {
        id: pinchArea
        anchors.fill: parent
        enabled: cardGroupListViewItem.interactiveList && !cardGroupListViewItem.draggedWindow
        property real _initialRatio: 0.1
        property bool _isCardAloneInGroup: true
        property bool _pinching: false
        onPinchStarted: {
            _pinching = true;
            var currentGroup = listCardGroupsModel.get(internalListView.currentIndex);
            _isCardAloneInGroup = (currentGroup.windowList.count === 1);
            if(_isCardAloneInGroup) {
                // pinch to zoom
                _initialRatio = cardGroupListViewItem.cardScale;
            } else {
                // pinch to spread
                _initialRatio = currentGroup.spreadRatio;
            }
        }
        onPinchFinished: _pinching = false
        onPinchUpdated: (pinch) => {
            var newRatio = _initialRatio*pinch.scale;
            if(_isCardAloneInGroup) {
                // pinch to zoom
                cardGroupListViewItem.cardScale = Math.max(0.2, Math.min(0.7, newRatio));
            } else {
                // pinch to spread
                listCardGroupsModel.get(internalListView.currentIndex).spreadRatio =
                        cardGroupListViewItem.pinchedSpread(_initialRatio, pinch.scale);
            }
        }

        ListView {
            id: internalListView

            anchors.fill: parent
            // fanScroll's drag of the groups (stripOffset)
            transform: Translate { x: cardGroupListViewItem.stripOffset }

            // The current group in the middle: LunaSysMgr slid the active
            // group to the centre of the screen (slideAllGroups). Every
            // group is one card wide to the list, the card it is laid out
            // around in its middle (CardGroupDelegate), so a range one card
            // wide puts that card in the middle of the screen.
            preferredHighlightBegin: width/2-cardWindowWidth/2
            preferredHighlightEnd: width/2+cardWindowWidth/2
            highlightRangeMode: ListView.StrictlyEnforceRange
            highlightFollowsCurrentItem: true
            // Slid to the group it is given, 300 ms, as LunaSysMgr slid all
            // the groups (slideAllGroups, cardSlideDuration), in webOS 2.2.4
            // and LunaCE; it jumped there. Not while a pinch resizes the
            // middle group, which it keeps in the middle as it goes. Nor to a
            // new card, which opens from the middle as it did: LunaSysMgr
            // brought that up from below the screen (CardLoading), and slid
            // to, it opened from the side.
            highlightMoveDuration: (AppTweaks.disableAnimations || pinchArea._pinching || _toNewCard || _closing) ? 0 : 300
            property bool _toNewCard: false
            //! A group is being closed: see __beforeClose
            property bool _closing: false
            maximumFlickVelocity: width*10
            flickDeceleration: 0

            model: groupsDataModel
            // LunaSysMgr measured the gap between the cards as drawn; a group
            // beside the middle one is scaled down about its centre, so its
            // edge is in by that much of a card.
            spacing: groupGap - (1 - sideGroupScale) / 2 * cardWindowWidth
            orientation: ListView.Horizontal
            smooth: !internalListView.moving
            focus: true
            interactive: cardGroupListViewItem.interactiveList && !cardGroupListViewItem.draggedWindow &&
                         !cardGroupListViewItem.loadingCardShown && !cardGroupListViewItem.fanScrolls &&
                         !cardGroupListViewItem.quickLaunchUp
            //! The middle group when a finger started dragging the list, until
            //! it has come to rest again
            property int indexAtDrag: -1
            onDraggingChanged: {
                if (!dragging)
                    return;
                backToRest.stop();
                if (indexAtDrag < 0)
                    indexAtDrag = currentIndex;
            }
            onMovementEnded: if (!cardGroupListViewItem.quickLaunchUp) indexAtDrag = -1
            snapMode: ListView.SnapOneItem

            // A horizontal drag while the middle group scrolls inside itself
            // (above). In scene coordinates: the list's own move as it goes.
            DragHandler {
                id: fanScroll
                objectName: "fanScroll"
                target: null
                yAxis.enabled: false
                enabled: (cardGroupListViewItem.fanScrolls || active) && cardGroupListViewItem.interactiveList
                         && !cardGroupListViewItem.quickLaunchUp
                // Not given up once it has the touch: the cards turn as the
                // fan moves, the finger's way across goes partly along a
                // card's own up and down, and its swipe away took the touch.
                // A Flickable takes it all the same, so the cards' swipe is
                // off while this drags (fanDragging).
                grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
                                 | PointerHandler.CanTakeOverFromHandlersOfSameType
                property real lastX: 0
                property bool locked: false
                property bool inGroup: false
                property real stripFromX: 0
                property real stripFromOffset: 0
                property int startIndex: 0
                // The lock move, once a touch, whichever of active and the
                // centroid changes first
                function lock() {
                    locked = true;
                    stripBack.stop();
                    var x = centroid.scenePosition.x;
                    startIndex = internalListView.currentIndex;
                    // The whole way from the press, as LunaSysMgr gave the
                    // lock move: no lag behind the finger.
                    var total = x - centroid.scenePressPosition.x;
                    inGroup = !cardGroupListViewItem.__fanAtEdge(total);
                    stripFromX = centroid.scenePressPosition.x;
                    stripFromOffset = cardGroupListViewItem.stripOffset;
                    lastX = x;
                    if( inGroup )
                        cardGroupListViewItem.__scrollFan(total);
                    else
                        cardGroupListViewItem.stripOffset = stripFromOffset + (x - stripFromX);
                }
                onActiveChanged: {
                    if( active ) {
                        if( !locked ) lock();
                    }
                    else {
                        if( locked )
                            cardGroupListViewItem.__fanDragEnded(inGroup, centroid.velocity.x, startIndex);
                        locked = false;
                    }
                }
                onCentroidChanged: {
                    if( !active ) return;
                    if( !locked ) { lock(); return; }
                    var x = centroid.scenePosition.x, d = x - lastX;
                    lastX = x;
                    if( d === 0 ) return;
                    if( inGroup ) {
                        if( !cardGroupListViewItem.__fanAtEdge(d) ) {
                            cardGroupListViewItem.__scrollFan(d);
                            return;
                        }
                        // at its end: the groups move for the rest of the touch
                        inGroup = false;
                        stripFromX = x - d;
                        stripFromOffset = cardGroupListViewItem.stripOffset;
                    }
                    cardGroupListViewItem.stripOffset = stripFromOffset + (x - stripFromX);
                }
            }

            // On a phone, a tap on empty space beside the middle group moves
            // one group that way, as on webOS 2.2.4 (CardWindowManager::
            // handleTapGestureMinimized, outside CardGroup::withinColumn).
            // LunaCE did nothing there, so neither does a tablet. Only empty
            // space gets here: a card takes its own tap (CardWindowWrapper,
            // groupSelect for a side group's), and the middle group's column
            // is the middle card's to swipe, so a tap there does nothing, as
            // it did on 2.2.4.
            //
            // Held there, on a phone or a tablet, it moves one group that way
            // too, after the hold time cards have (CardWindowWrapper), as on
            // webOS 2.2.4 and LunaCE (handleTapAndHoldGestureMinimized: a
            // hold not on a card of the middle group).
            TapHandler {
                id: besideGroupTap
                objectName: "besideGroupTap"
                enabled: internalListView.interactive
                gesturePolicy: TapHandler.DragThreshold
                longPressThreshold: Settings.tabletUi ? 0.7 : 0.5
                // Declared in a ListView, it is the content item's: the point
                // and the group's x are both in its coordinates.
                function sideOf(x) {
                    var group = internalListView.currentItem;
                    return x < group.x + group.width / 2 ? -1 : 1;
                }
                onTapped: (eventPoint) => {
                    if( !Settings.tabletUi && internalListView.currentItem )
                        cardGroupListViewItem.stepGroup(sideOf(eventPoint.position.x));
                }
                onLongPressed: {
                    if( internalListView.currentItem )
                        cardGroupListViewItem.stepGroup(sideOf(point.position.x));
                }
            }

            // The groups left close up in 300 ms, easing out, when one goes,
            // as LunaSysMgr slid them together (removeCardFromGroup, then
            // slideAllGroups); they jumped.
            removeDisplaced: Transition {
                enabled: !internalListView._closing
                NumberAnimation { property: "x"; duration: AppTweaks.disableAnimations ? 0 : 300; easing.type: Easing.OutQuart }
            }

            onCurrentIndexChanged: {
                if( internalListView.currentIndex>=0 )
                    cardGroupListViewItem.currentCardChanged()
            }


            function delayedCardSelect(windowToSelect) {
                cardSelectTimer._windowToSelect = windowToSelect;
                cardSelectTimer._tries = 0;
                cardSelectTimer.start();
            }
            // A card can be listed before its wrapper is made, when the
            // surface is mapped: it can only be opened once it has one.
            Timer {
                id: cardSelectTimer
                running: false; repeat: false; interval: 10
                onTriggered: {
                    if(!_windowToSelect) return;
                    if(_windowToSelect.userData) {
                        internalListView._toNewCard = true;
                        cardGroupListViewItem.cardSelect(_windowToSelect);
                        internalListView._toNewCard = false;
                    }
                    else if(++_tries < 50) start();
                }
                property Item _windowToSelect
                property int _tries: 0
            }

            function setCurrentCardIndex(newIndex) {
                internalListView.currentIndex = newIndex
            }

            Keys.onPressed: (event) => {
                if (cardGroupListViewItem.isCardedViewActive) {
                    if (event.key === Qt.Key_Left) {
                        event.accepted = true;
                        // cycle between stacks of cards
                        setCurrentCardIndex(Math.max(currentIndex-1,0));
                        /* cycle between cards
                        var groupIndex = listCardGroupsModel.setCurrentCard(currentActiveWindow());
                        var group = listCardGroupsModel.get(groupIndex);
                        listCardGroupsModel.setCurrentCardInGroup(group, Math.max(group.currentCardInGroup-1,0));
                        */
                    }
                    if (event.key === Qt.Key_Right) {
                        event.accepted = true;
                        // cycle between stacks of cards
                        setCurrentCardIndex(Math.min(currentIndex+1,internalListView.count-1));
                        /* cycle between cards
                        var groupIndex = listCardGroupsModel.setCurrentCard(currentActiveWindow());
                        var group = listCardGroupsModel.get(groupIndex);
                        listCardGroupsModel.setCurrentCardInGroup(group, Math.min(group.currentCardInGroup+1,group.windowList.count-1));
                        */
                    }
                }
            }
        }

        // This item is used during a Drag'n'Drop operation, to
        // temporarily hold the dragged card. The card's place in the groups
        // follows it while it is dragged; this is only where it is drawn.
        Item {
            id: containerForDraggedCard

            visible: false
            anchors.fill: internalListView
            // LunaSysMgr's dragged card (CardWindowManager::enterReorder)
            opacity: 0.8

            Item {
                id: cardWindowWrapper
                // A card is let go of from here (CardWindowDelegate)
                objectName: "draggedCardLayer"

                anchors.fill: parent

                // On a tablet the held card keeps its shadow, as on LunaCE,
                // whose shadow was the card's own (CardWindow's
                // CardDropShadowEffect, left on by enterReorder). webOS 2.2.4
                // lifted it without one. As CardWindowDelegate's.
                BorderImage {
                    id: draggedCardShadow
                    objectName: "draggedCardShadow"
                    readonly property Item card: cardGroupListViewItem.draggedWindow ? cardGroupListViewItem.draggedWindow.userData : null
                    visible: Settings.tabletUi && !!card && card.parent === cardWindowWrapper
                    source: Qt.resolvedUrl("../images/card-shadow-tile.png")
                    readonly property real tileScale: card && card.width > 0 && cardGroupListViewItem.width > 0
                                                      ? Units.gu(1) / 10 * card.width / cardGroupListViewItem.width : 1
                    width: card ? card.width / tileScale + 2*20 : 0
                    height: card ? card.height / tileScale + 2*20 : 0
                    x: card ? card.x + (card.width - width) / 2 : 0
                    y: card ? card.y + (card.height - height) / 2 + 5 * tileScale : 0
                    scale: tileScale
                    border { left: 43; top: 43; right: 43; bottom: 43 }
                    horizontalTileMode: BorderImage.Stretch
                    verticalTileMode: BorderImage.Stretch
                }

                function setDraggedWindow(windowUserData) {
                    // Where the finger holds it: a card turned in its fan
                    // comes out straight, as LunaSysMgr lifted it (rot 0,
                    // handleMouseMoveReorder), and the point under the
                    // finger stays there. Placed by its corner, a turned
                    // card jumped, and the drag went that far off the finger.
                    var hot = windowUserData.Drag.hotSpot;
                    var under = mapFromItem(windowUserData, hot.x, hot.y);
                    // delete old anchors
                    windowUserData.anchors.fill = undefined;

                    // reparent
                    windowUserData.parent = cardWindowWrapper;

                    // set correct position
                    windowUserData.x = under.x - hot.x;
                    windowUserData.y = under.y - hot.y;
                    windowUserData.visible = true;
                }
            }

            DropArea {
                anchors.fill: parent

                onEntered: (drag) => cardGroupListViewItem.__dragMovedTo(mapToItem(internalListView, drag.x, drag.y))
                onPositionChanged: (drag) => cardGroupListViewItem.__dragMovedTo(mapToItem(internalListView, drag.x, drag.y))
            }

            function startDrag(window) {
                // this must be done *before* reparenting the window, otherwise the MouseArea will become hidden and this will cancel the mouse event
                containerForDraggedCard.visible = true;
                cardWindowWrapper.setDraggedWindow(window.userData);
            }
            function stopDrag() {
                containerForDraggedCard.visible = false;
            }
        }
    }

    ///////// Drag'n'drop //////////
    //
    // A held card can be dragged to another place in its group, into another
    // group, or out into a group of its own, as on LunaSysMgr
    // (CardWindowManager's ReorderState). The window stays in the model the
    // whole time and is moved there as the finger goes, so it always has
    // exactly one place: whatever ends the drag - a release anywhere, a
    // cancelled touch, a card opening or closing, the card view going away -
    // the card goes back into that place, with its shadow.
    //
    // Where the card goes is LunaSysMgr's ReorderState, the same in webOS
    // 2.2.4 and LunaCE, not wherever the finger is: the group the card is in
    // is always the one in the middle, so a finger held still over the
    // groups beside it would have found another group under it after each
    // move and sent the card on, group after group.
    //
    // - In the middle of the view (three fifths; a card wide on a tablet)
    //   the card only changes its
    //   place in its own group, to the one under the finger
    //   (moveReorderSlotCenter).
    // - In the outer fifth on either side (getReorderZone; on a tablet what
    //   is left beside a card in the middle) it steps that way,
    //   one place at a time, for as long as the finger stays there: up or
    //   down its group, then out into a group of its own, then into the next
    //   group at its near end (moveReorderSlotRight and Left). A step within
    //   the group takes 350 ms (cardShuffleReorder) and a step between
    //   groups 500 ms (cardGroupReorder) before the next one.

    //! The window being dragged, if any
    property Item draggedWindow: null

    //! The zone the finger is in: -1 left, 0 the middle, 1 right
    property int __reorderZone: 0

    Timer {
        id: reorderStep
        onTriggered: {
            if( cardGroupListViewItem.__reorderZone !== 0 )
                cardGroupListViewItem.__stepCard(cardGroupListViewItem.__reorderZone);
            else if( __pendingDragPoint )
                cardGroupListViewItem.__dragMovedTo(__pendingDragPoint);
        }
        property var __pendingDragPoint: null
    }

    //! One group to the left (-1) or to the right (1), not past either end
    function stepGroup(step) {
        var to = internalListView.currentIndex + step;
        if( to >= 0 && to < internalListView.count )
            internalListView.currentIndex = to;
    }

    function startCardDrag(window) {
        var wrapper = window ? window.userData : null;
        if( !wrapper ) return;

        // A card held in a group beside the middle one is not lifted: the
        // strip moves one group that way, as on webOS 2.2.4 and LunaCE
        // (handleTapAndHoldGestureMinimized: a hold not on a card of the
        // middle group).
        var held = listCardGroupsModel.find(window);
        if( held && held.group !== internalListView.currentIndex &&
            isCardedViewActive && visible && !draggedWindow ) {
            wrapper.cancelDrag();
            stepGroup(held.group < internalListView.currentIndex ? -1 : 1);
            return;
        }

        var refusal = "";
        if( !enableDragnDrop )
            refusal = "Drag'n'drop is currently disabled.";
        else if( draggedWindow )
            refusal = "A Drag'n'drop transaction is already ongoing.";
        else if( !isCardedViewActive || !visible )
            refusal = "Cards can only be moved in the card view.";
        else if( listCardGroupsModel.listCardsModel.count < 2 || !listCardGroupsModel.find(window) )
            refusal = "There is nowhere else to put this card.";
        if( refusal ) {
            console.log(refusal);
            wrapper.cancelDrag();
            return;
        }

        console.log("Entering drag'n'drop mode...");
        draggedWindow = window;
        reorderStep.__pendingDragPoint = null;
        __reorderZone = 0;
        containerForDraggedCard.startDrag(window);
    }

    function endCardDrag() {
        if( !draggedWindow ) return;

        var window = draggedWindow;
        draggedWindow = null;
        reorderStep.stop();
        reorderStep.__pendingDragPoint = null;
        __reorderZone = 0;
        containerForDraggedCard.stopDrag();
        // Ended from here rather than by the card: let go of it too, so that
        // its place takes it back.
        if( window.userData )
            window.userData.cancelDrag();

        var groupIndex = listCardGroupsModel.setCurrentCard(window);
        if( groupIndex >= 0 )
            internalListView.currentIndex = groupIndex;
        console.log("Exited drag'n'drop mode.");
    }

    //! End any drag, the card going to where it was last put
    function cancelCardDrag() {
        endCardDrag();
    }

    // LunaSysMgr cancelled a reorder when the card view stopped being one
    // (maximize, lock, dock) - see CardWindowManager's signalExitReorder.
    onIsCardedViewActiveChanged: if( !isCardedViewActive ) cancelCardDrag()
    onVisibleChanged: if( !visible ) cancelCardDrag()

    //! The delegate of group i, or null. ListView.itemAtIndex() gave null
    //! for a group on the screen, even the current one, once groups had
    //! been closed and made again: a held card then never moved in its
    //! group.
    function __groupItem(i) {
        if( i === internalListView.currentIndex && internalListView.currentItem )
            return internalListView.currentItem;
        var items = internalListView.contentItem.children;
        for( var k = 0; k < items.length; ++k )
            if( items[k].groupIndex === i ) return items[k];
        return null;
    }

    // point is in internalListView's coordinates
    function __dragMovedTo(point) {
        if( !draggedWindow ) return;

        // The outer fifths on webOS 2.2.4 (getReorderZone: w/5). LunaCE
        // made the middle zone the active card's width (width * kActiveScale
        // * miniScale, the pinch included), which leaves about 24 % on
        // either side of a TouchPad.
        var edge = Settings.tabletUi ? (internalListView.width - cardWindowWidth) / 2
                                     : internalListView.width / 5;
        var zone = point.x < edge ? -1 : (point.x > internalListView.width - edge ? 1 : 0);
        if( zone !== __reorderZone ) {
            __reorderZone = zone;
            // Into an edge: a step at once, then one each time the last
            // has settled.
            if( zone !== 0 ) {
                reorderStep.__pendingDragPoint = null;
                __stepCard(zone);
                return;
            }
        }
        if( zone !== 0 ) return;

        if( reorderStep.running ) {
            reorderStep.__pendingDragPoint = point;
            return;
        }
        reorderStep.__pendingDragPoint = null;

        // In the middle: its place in its own group, by where its middle is
        var pos = listCardGroupsModel.find(draggedWindow);
        var group = pos ? __groupItem(pos.group) : null;
        var held = draggedWindow.userData;
        if( !group || !held ) return;
        var middle = held.mapToItem(group, held.width / 2, held.height / 2);
        listCardGroupsModel.moveWindow(draggedWindow, pos.group, group.slotFor(pos.card, middle.x));
        var after = listCardGroupsModel.find(draggedWindow);
        if( after && after.card !== pos.card )
            reorderStep.restart();
    }

    //! One step of the dragged card to the right (1) or left (-1)
    function __stepCard(direction) {
        reorderStep.stop();
        var pos = listCardGroupsModel.find(draggedWindow);
        if( !pos ) return;
        var size = listCardGroupsModel.get(pos.group).windowList.count;
        var groups = listCardGroupsModel.count;
        var withinGroup = direction > 0 ? pos.card < size - 1 : pos.card > 0;

        if( withinGroup ) {
            // Up or down its group
            listCardGroupsModel.moveWindow(draggedWindow, pos.group,
                                           direction > 0 ? pos.card + 2 : pos.card - 1);
        }
        else if( size > 1 ) {
            // Out of its group, into one of its own on that side
            listCardGroupsModel.moveWindowToNewGroup(draggedWindow,
                                                     direction > 0 ? pos.group + 1 : pos.group);
        }
        else if( direction > 0 ? pos.group < groups - 1 : pos.group > 0 ) {
            // Alone: into the next group, at the end it comes in by
            var next = listCardGroupsModel.get(pos.group + direction);
            listCardGroupsModel.moveWindow(draggedWindow, pos.group + direction,
                                           direction > 0 ? 0 : next.windowList.count);
        }
        else {
            // Alone at the end of the list: nowhere to go
            return;
        }

        var after = listCardGroupsModel.find(draggedWindow);
        if( !after ) return;
        internalListView.currentIndex = after.group;
        reorderStep.interval = withinGroup ? 350 : 500;
        reorderStep.restart();
    }

    ///////// Closing cards //////////
    //
    // A card thrown away leaves its group at once, as on LunaSysMgr
    // (CardWindowManager::closeWindow, then removeCardFromGroup), rather than
    // when its app's surface goes, which can take a while or never happen.
    // Kept in the group meanwhile, it sat there swiped out of sight, and as
    // the current group it was the one in the middle, so the card left on
    // its own was off to one side. An app that is still there after a while
    // has ignored the close, and gets its card back.

    property var __closingWindows: []

    // The groups left close up in 300 ms, OutQuart, as LunaSysMgr slid them
    // together (removeCardFromGroup, then slideAllGroups). Not left to the
    // ListView: with the current group gone, it showed the one before it in
    // the middle for a frame, put it back at the side and only then slid it;
    // and it followed the one after it while that slid itself, so that all
    // of them went too far and came back. So the list is laid out for good
    // at once, and the groups are drawn sliding there from where they were:
    // those before the closed one by one distance, those after it by another.
    property bool __removingLoadingCard: false
    // Where the groups beside it were drawn, undefined for none
    property var __leftBefore
    property var __rightBefore
    property int __closedGroup: -1
    //! A new card's group, which comes up in its place (addLoadingCard)
    property int __newGroup: -1
    property real __closeFromLeft: 0
    property real __closeFromRight: 0
    property real __closeUp: 0
    NumberAnimation {
        id: closeUpAnimation
        target: cardGroupListViewItem
        property: "__closeUp"
        from: 1; to: 0
        duration: AppTweaks.disableAnimations ? 0 : 300; easing.type: Easing.OutQuart
    }

    function closeUpShift(i) {
        return i === __newGroup ? 0 : __closeUp * (i < __closedGroup ? __closeFromLeft : __closeFromRight);
    }
    //! Slide the groups before index at from where they were to where they are
    //! now, and those from it on, but newGroup (-1 for none) stays. The places
    //! are __drawnX's of one group on each side.
    function __slideGroups(at, newGroup, leftWas, leftIs, rightWas, rightIs) {
        __closedGroup = at;
        __newGroup = newGroup;
        // No group on that side: nothing to slide. Never NaN, which would end
        // up in the groups' transform: Qt aborts when it rounds one.
        __closeFromLeft = leftWas === undefined || leftIs === undefined ? 0 : leftWas - leftIs;
        __closeFromRight = rightWas === undefined || rightIs === undefined ? 0 : rightWas - rightIs;
        __closeUp = 1;
        closeUpAnimation.start();
    }
    function __drawnX(i) {
        var item = i >= 0 ? internalListView.itemAtIndex(i) : null;
        return item ? item.mapToItem(internalListView, 0, 0).x : undefined;
    }
    function __beforeClose(group) {
        if( !isCardedViewActive || draggedWindow || __removingLoadingCard ) return;
        __leftBefore = __drawnX(group - 1);
        __rightBefore = __drawnX(group + 1);
        internalListView._closing = true;
    }
    function __afterClose(group) {
        if( !internalListView._closing ) return;
        closeUpAnimation.stop();
        __closeUp = 0;
        internalListView.forceLayout();
        var left = __drawnX(group - 1), right = __drawnX(group);
        internalListView._closing = false;
        __slideGroups(group, -1, __leftBefore, left, __rightBefore, right);
    }

    Timer {
        id: closingTimeout
        interval: 5000
        onTriggered: cardGroupListViewItem.__restoreUnclosed()
    }

    function throwAway(window) {
        updateKeysForwardTo(false);
        if( listCardGroupsModel.find(window) ) {
            if( window === draggedWindow )
                cancelCardDrag();
            listCardGroupsModel.removeWindow(window);
            __closingWindows.push(window);
            closingTimeout.restart();
        }
        cardRemove(window);
    }

    function __restoreUnclosed() {
        var stillThere = [];
        for( var i = 0; i < listCardGroupsModel.listCardsModel.count; ++i ) {
            var window = listCardGroupsModel.listCardsModel.get(i);
            if( __closingWindows.indexOf(window) >= 0 )
                stillThere.push(window);
        }
        __closingWindows = [];
        for( var j = 0; j < stillThere.length; ++j ) {
            console.log("Card " + stillThere[j] + " was thrown away but did not close; putting it back");
            listCardGroupsModel.restoreWindow(stillThere[j]);
        }
    }

    //! The card of an application that is starting, in the middle of the
    //! card view; the other groups slide aside for it, as on LunaSysMgr.
    function addLoadingCard(loadingCard) {
        cancelCardDrag();
        // Laid out for good at once, and the other groups drawn sliding there,
        // as when one closes (__beforeClose). Slid by the ListView, the new
        // card went along with it: it came up at the side, swung past the
        // middle and back.
        var before = [];
        for( var i = 0; i < internalListView.count; ++i ) before.push(__drawnX(i));
        internalListView._toNewCard = true;
        var groupIndex = listCardGroupsModel.addLoadingCard(loadingCard);
        internalListView.currentIndex = groupIndex;
        closeUpAnimation.stop();
        __closeUp = 0;
        internalListView.forceLayout();
        internalListView._toNewCard = false;
        __slideGroups(groupIndex, groupIndex, before[groupIndex - 1], __drawnX(groupIndex - 1),
                                              before[groupIndex], __drawnX(groupIndex + 1));
    }

    //! Take a loading card out again. In the middle, the group before it
    //! goes there; anywhere else the middle group stays where it is - it
    //! can be a card opened since, which stayed open beside the new middle.
    function removeLoadingCard(loadingCard) {
        var pos = listCardGroupsModel.find(loadingCard);
        if( !pos ) return;
        var wasCurrent = pos.group === internalListView.currentIndex;
        __removingLoadingCard = true;
        listCardGroupsModel.removeWindow(loadingCard);
        __removingLoadingCard = false;
        if( wasCurrent && listCardGroupsModel.count > 0 )
            internalListView.currentIndex = Math.max(0, Math.min(pos.group - 1, listCardGroupsModel.count - 1));
    }

    function currentActiveWindow() {
        if( internalListView.currentIndex >= 0 ) {
            return listCardGroupsModel.getCurrentCardOfGroup(listCardGroupsModel.get(internalListView.currentIndex));
        }

        return null;
    }

    function setCurrentActiveWindow(window) {
        // Brought forward again before it closed (the app was launched
        // again): it gets its card back.
        if( __closingWindows.indexOf(window) >= 0 && !listCardGroupsModel.find(window) ) {
            __closingWindows.splice(__closingWindows.indexOf(window), 1);
            listCardGroupsModel.restoreWindow(window);
        }
        var foundGroupIndex = listCardGroupsModel.setCurrentCard(window);
        if( foundGroupIndex>=0 ) {
            internalListView.setCurrentCardIndex(foundGroupIndex);
        }
        updateKeysForwardTo(true);
    }

    function updateKeysForwardTo(addWindow) {
        if (addWindow)
            Keys.forwardTo = [internalListView, currentActiveWindow()];
        else
            Keys.forwardTo = [internalListView];
    }
}

