/*
 * Copyright (C) 2013 Christophe Chapuis <chris.chapuis@gmail.com>
 * Copyright (C) 2015 Herman van Hazendonk <github.com@herrie.org>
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
import QtQuick.Controls.LuneOS 2.0
//import QtQuick.Controls.Styles 1.1
import QtQml 2.15
import LunaNext.Common 0.1
import LuneOS.Service 1.0
import LuneOS.Components 1.0

import "LauncherTabs.js" as LauncherTabs
import "LaunchParams.js" as LaunchParams
import "FullLauncherSelection.js" as Selection
import "../Utils"
import "../LunaSysAPI" as LunaSysAPI
import "../AppTweaks"


Item {
    id: fullLauncher

    property real iconSize: Units.gu(12)
    property real bottomMargin: Units.gu(8)

    /*
     * On a tablet the launcher is laid out the way webOS 3 laid it out on the
     * TouchPad (LunaCE launcher3, conf/launcher3/*.conf): 128 px cells with a
     * 64 px icon, at most 7 to a row, rows 10 px apart, the grid 27 px in from
     * the left and 20 px under the tabs. Those numbers are TouchPad pixels;
     * WebOSPx.px() turns them into this screen's.
     */
    readonly property bool webOSTabletLayout: Settings.tabletUi

    /*
     * A phone is laid out as Lunacy laid webOS 3's launcher out on one
     * (Lunacy Docs/phone.md, Launcher.Phone), the TouchPad's parts tightened
     * for a screen a third as wide: cells 84 wide and 112 tall around a 56 px
     * icon, as many columns as fit between 6 px margins with the rest shared
     * out as gaps either side of each cell, rows 9 px apart and 14 px under
     * a 40 px tab bar whose 150 px tabs scroll sideways.
     */
    readonly property bool webOSPhoneLayout: !Settings.tabletUi
    readonly property real webOSCellWidth: webOSTabletLayout ? tabletCellSize : WebOSPx.px(84)
    readonly property real webOSCellHeight: webOSTabletLayout ? tabletCellSize : WebOSPx.px(112)
    readonly property real phoneMargin: WebOSPx.px(6)
    readonly property int phoneColumns: Math.max(1, Math.floor((width - 2 * phoneMargin) / webOSCellWidth))
    readonly property real phoneColumnGap: Math.max(0, Math.floor((width - 2 * phoneMargin - phoneColumns * webOSCellWidth) / phoneColumns))

    readonly property real tabletCellSize: WebOSPx.px(128)
    readonly property real tabletGridLeftMargin: WebOSPx.px(27)
    readonly property real tabletGridTopMargin: WebOSPx.px(20)
    readonly property real tabletRowGap: WebOSPx.px(10)
    // LunaCE's reorderableiconlayout: try 7 columns, then fewer, until the
    // spacing left between them is positive. 12 px per column of the widest
    // row may overlap the cells' transparent margins.
    readonly property int tabletColumns: {
        for (var n = 7; n > 2; --n) {
            if (tabletColumnGap(n) > 0) return n;
        }
        return 2;
    }
    function tabletColumnGap(n) {
        var free = width - tabletCellSize * (n + 1) + WebOSPx.px(12) * 7;
        return Math.floor(free / (n - 1));
    }

    property real appIconWidth: webOSTabletLayout ? WebOSPx.px(100) : WebOSPx.px(80)

    property real cellWidth: webOSTabletLayout ? tabletCellSize + Math.max(0, tabletColumnGap(tabletColumns))
                                               : webOSCellWidth + phoneColumnGap
    property real cellHeight: webOSTabletLayout ? tabletCellSize + tabletRowGap
                                                : webOSCellHeight + WebOSPx.px(9)

    property bool isEditionActive: false
    //! A quick launch is up over it (the tablets' wave, which can start on
    //! top of it): the grid and its pages stop, a drag they had already
    //! taken from the finger is let go, and they go back to where it found
    //! them
    property bool scrollingStopped: false

    //! The app being dragged out of the grid (its draggingActive says when).
    //! Launcher draws it again above the launch bar while it is dragged.
    readonly property Item draggedIcon: draggedLauncherIcon

    // The Android tab is optional: it is only useful on the devices that ship
    // Waydroid, and without it the Android apps stay on the Apps tab.
    readonly property bool androidTabEnabled: AppTweaks.androidTabTweakValue === true ||
                                              AppTweaks.androidTabTweakValue === "true"

    // the launcher placements the user made themselves, shared by all tabs
    property LauncherTabConfig launcherTabConfig: LauncherTabConfig {}

    signal startLaunchApplication(string appId, var appParams)

    onAndroidTabEnabledChanged: __syncTabs();
    Connections {
        target: fullLauncher.launcherTabConfig
        function onUserTabsChanged() { fullLauncher.__syncTabs(); }
        function onLabelsChanged() { fullLauncher.__syncTabs(); }
    }

    onIsEditionActiveChanged: {
        addTabShown = false;
        if( !fullLauncher.isEditionActive ) saveLauncherLayout();
    }

    // Hand the layout of every tab over at once: saving them one by one would
    // let a tab that had not saved yet rebuild itself from a half-updated
    // configuration, and lose the app that was just dragged into it.
    function saveLauncherLayout() {
        var layouts = [];

        for( var i = 0; i < tabContentList.count; ++i ) {
            var tabContent = tabContentList.itemAtIndex(i);
            if( !tabContent ) continue; // delegate not created, leave that tab alone

            var tabModel = tabContent.launcherGridView.model;
            var appIds = [];
            for( var j = 0; j < tabModel.count; ++j ) {
                var appId = tabModel.get(j).id;
                if( !!appId ) appIds.push(appId); // skip a drag placeholder
            }

            layouts.push({tab: tabContent.tabId, appIds: appIds});
        }

        fullLauncher.launcherTabConfig.setLayouts(layouts);
    }

    /*
     * App groups (webOS CE's launcher folders, LunaCE reorderablepage.cpp and
     * groupoverlay.cpp). An app dragged so that its icon stays over the middle
     * 60 % of another for 300 ms lights that one up, and dropped there the two
     * make a group named "Group", or it joins that group. Over the rest of a
     * cell the drag reorders, as before. A group can be dragged like an app,
     * but not into another group, nor onto the launch bar.
     */
    readonly property real groupCore: 0.6
    readonly property int groupDwellMs: 300
    //! The id of the icon the drag has stayed over the middle of: a drop now makes a group
    property string groupTargetId: ""
    property string __groupHoverId: ""
    Timer {
        id: groupDwell
        interval: fullLauncher.groupDwellMs
        onTriggered: fullLauncher.groupTargetId = fullLauncher.__groupHoverId
    }

    //! Whether the drag at point (in grid coordinates) is over the middle of
    //! another icon, and so waits there rather than reorders
    function hoverForGroup(grid, source, point) {
        var id = groupCandidateAt(grid, source, point);
        if( id !== "" ) {
            if( id !== __groupHoverId ) {
                __groupHoverId = id;
                groupTargetId = "";
                groupDwell.restart();
            }
            return true;
        }
        endGroupHover();
        return false;
    }
    //! The id of the icon whose middle the drag at point (in grid coordinates)
    //! is over, "" for none that it could make a group with
    function groupCandidateAt(grid, source, point) {
        var contentPoint = Qt.point(point.x, point.y + grid.contentY);
        // The drag's hot spot is the dragged cell's centre; the icon is
        // drawn in the webOS cell at its top left
        contentPoint.x -= (fullLauncher.cellWidth - fullLauncher.webOSCellWidth) / 2;
        contentPoint.y -= (fullLauncher.cellHeight - fullLauncher.webOSCellHeight) / 2;
        var index = grid.indexAt(contentPoint.x, contentPoint.y);
        var item = index >= 0 ? grid.itemAtIndex(index) : null;
        if( source && !source.isGroup && item && item.modelId !== "" && item.modelId !== source.modelId ) {
            var half = fullLauncher.webOSCellWidth * groupCore / 2;
            var centreX = item.x + fullLauncher.webOSCellWidth / 2;
            var centreY = item.y + fullLauncher.webOSCellHeight / 2;
            if( Math.abs(contentPoint.x - centreX) < half && Math.abs(contentPoint.y - centreY) < half )
                return item.modelId;
        }
        return "";
    }
    function endGroupHover() {
        groupDwell.stop();
        __groupHoverId = "";
        groupTargetId = "";
    }

    function __memberOf(source) {
        return { id: source.modelId, title: source.modelTitle, icon: source.modelIcon,
                 params: LaunchParams.toModel(source.modelParams), removable: !!source.modelRemovable };
    }
    function __indexOfId(model, id) {
        for( var i = 0; i < model.count; ++i )
            if( model.get(i).id === id ) return i;
        return -1;
    }

    //! The dragged app (source) let go over targetId, which is lit
    function dropIntoGroup(model, targetId, source) {
        var config = fullLauncher.launcherTabConfig;
        var index = __indexOfId(model, targetId);
        if( index < 0 ) return;
        var member = __memberOf(source);
        var target = model.get(index);
        if( config.isGroup(targetId) ) {
            var members = JSON.parse(target.members);
            members.push(member);
            config.addToGroup(targetId, member.id);
            model.setProperty(index, "members", JSON.stringify(members));
        }
        else {
            var first = { id: target.id, title: target.title, icon: target.icon,
                          params: LaunchParams.toModel(target.params), removable: !!target.removable };
            var groupId = config.makeGroup(target.id, member.id);
            model.set(index, model.groupEntry(groupId, config.defaultGroupName, [first, member]));
        }
        // Saved at once, not when edit mode ends, so that whatever rebuilds the
        // tabs from the saved layout next finds the group in it
        Qt.callLater(saveGroupChange);
    }

    /*
     * A group change is saved with the layout of every tab, but the tabs are
     * not rebuilt from it: the grid shows the change already, and rebuilding
     * every tab's icons is what made a drop onto a group hang on a phone.
     */
    property bool __savingGroupChange: false
    function saveGroupChange() {
        __savingGroupChange = true;
        saveLauncherLayout();
        __savingGroupChange = false;
    }

    //! The model the open group is in
    property var __groupModel: null

    function openGroup(icon) {
        var model = flkMouseArea.currentGrid ? flkMouseArea.currentGrid.model : null;
        if( !model || !icon || !icon.isGroup ) return;
        __groupModel = model;
        var members = [];
        try { members = JSON.parse(icon.modelMembers); } catch (e) {}
        var from = icon.mapToItem(fullLauncher, fullLauncher.webOSCellWidth / 2, fullLauncher.webOSCellHeight / 2);
        groupOverlay.open(icon.modelId, icon.modelTitle, members, from);
    }

    //! Held in the open group: the member goes back onto the page, after the group
    function popOutOfGroup(appId) {
        var model = __groupModel, groupId = groupOverlay.groupId;
        var index = model ? __indexOfId(model, groupId) : -1;
        if( index < 0 ) return;
        var members = groupOverlay.members.slice();
        var popped = null, left = [];
        for( var i = 0; i < members.length; ++i ) {
            if( members[i].id === appId ) popped = members[i];
            else left.push(members[i]);
        }
        if( !popped ) return;
        fullLauncher.launcherTabConfig.removeFromGroup(groupId, appId);
        var appEntry = function(m) {
            return { title: m.title, icon: m.icon, id: m.id, params: LaunchParams.toModel(m.params), removable: !!m.removable, members: "" };
        };
        model.insert(index + 1, appEntry(popped));
        if( left.length < 2 ) {
            // one member left is no group: it shows as itself
            if( left.length === 1 ) model.set(index, appEntry(left[0]));
            else model.remove(index);
            groupOverlay.close();
        }
        else {
            model.setProperty(index, "members", JSON.stringify(left));
            groupOverlay.members = left;
        }
        Qt.callLater(saveGroupChange);
    }

    function renameGroup(groupId, name) {
        fullLauncher.launcherTabConfig.renameGroup(groupId, name);
        var model = __groupModel;
        var index = model ? __indexOfId(model, groupId) : -1;
        if( index >= 0 ) model.setProperty(index, "title", String(name).trim());
        if( groupOverlay.groupId === groupId ) groupOverlay.name = String(name).trim();
    }

    /*
     * The tab row holds the built-in tabs, the Android tab right after Apps
     * when it is enabled, then the tabs the user added; each row's text is
     * the tab's id and its label the name the user gave it, if any. Rows
     * are moved, inserted and removed rather than rebuilt, so the pages of
     * the tabs that stay are kept.
     */
    function __syncTabs() {
        var config = fullLauncher.launcherTabConfig;
        var wanted = LauncherTabs.DEFAULT_TABS.slice();
        if( fullLauncher.androidTabEnabled )
            wanted.splice(1, 0, LauncherTabs.ANDROID_TAB);
        for( var u = 0; u < config.userTabs.length; ++u )
            wanted.push(config.userTabs[u].tabId);

        for( var i = 0; i < wanted.length; ++i ) {
            var at = -1;
            for( var j = i; j < launcherTabsModel.count; ++j ) {
                if( launcherTabsModel.get(j).text === wanted[i] ) { at = j; break; }
            }
            if( at < 0 )
                launcherTabsModel.insert(i, {text: wanted[i], label: config.labelOf(wanted[i])});
            else {
                if( at !== i )
                    launcherTabsModel.move(at, i, 1);
                launcherTabsModel.setProperty(i, "label", config.labelOf(wanted[i]));
            }
        }
        if( launcherTabsModel.count > wanted.length )
            launcherTabsModel.remove(wanted.length, launcherTabsModel.count - wanted.length);
    }

    // ---- webOS CE's tab editing (LunaCE pagetabbar.cpp, dimensionslauncher.cpp) ----

    //! The "+" that adds a tab shows, after a hold on the empty part of the tab row
    property bool addTabShown: false
    //! The Rename Tab / New Tab dialog is up, with the shell's keyboard
    readonly property bool tabDialogShown: tabNameDialog.visible

    function renameTabAt(index) {
        var row = launcherTabsModel.get(index);
        if( !row ) return;
        var config = fullLauncher.launcherTabConfig;
        tabNameDialog.tabId = row.text;
        tabNameDialog.show("Rename Tab", row.label || row.text, config.isUserTab(row.text), true);
    }

    function newTab() {
        addTabShown = false;
        if( !fullLauncher.launcherTabConfig.canAddTab ) return;
        tabNameDialog.tabId = "";
        tabNameDialog.show("New Tab", "New Tab", false, false);
    }

    //! A tab the user added goes, its apps to the end of the first tab
    //! (LauncherObject::deleteUserTab)
    function deleteTab(tabId) {
        var config = fullLauncher.launcherTabConfig;
        if( !config.isUserTab(tabId) ) return;
        var index = -1, appsIndex = -1;
        for( var i = 0; i < launcherTabsModel.count; ++i ) {
            if( launcherTabsModel.get(i).text === tabId ) index = i;
            if( launcherTabsModel.get(i).text === LauncherTabs.APPS_TAB ) appsIndex = i;
        }
        if( index < 0 ) return;
        var ids = function(tabIndex) {
            var item = tabContentList.itemAtIndex(tabIndex), out = [];
            if( !item ) return out;
            var m = item.launcherGridView.model;
            for( var j = 0; j < m.count; ++j )
                if( !!m.get(j).id ) out.push(m.get(j).id);
            return out;
        };
        config.setLayouts([{tab: LauncherTabs.APPS_TAB, appIds: ids(appsIndex).concat(ids(index))},
                           {tab: tabId, appIds: []}]);
        var wasCurrent = tabRowList.currentIndex === index;
        config.removeTab(tabId);
        if( wasCurrent || tabRowList.currentIndex >= launcherTabsModel.count )
            tabRowList.currentIndex = Math.max(0, index - 1);
    }

    state: "hidden"
    visible: false
    anchors.top: parent.bottom

    focus: true

    /*!
     * \brief Picking an app with the trackpad or the arrow keys.
     *
     * Whether an icon is the chosen one is the grid's own currentIndex, and this
     * says whether that choice is shown at all: there is no selection until an
     * arrow is pressed, so the launcher looks exactly as it always did for
     * anyone using it by touch. FullLauncherSelection.js does the moving, and
     * the comments there explain what the trackpad sends and how the selection
     * crosses from one tab into the next.
     */
    property bool keyboardSelectionActive: false

    onStateChanged: {
        addTabShown = false;
        if( state !== "visible" ) groupOverlay.close();
        // as a tap beside it does, or it is still up when the launcher returns
        if( state !== "visible" ) tabNameDialog.finish(tabNameDialog.keepOnTapAway, false);
        if( state !== "visible" ) Selection.reset();
    }

    Keys.onPressed: (event) => {
        // an open group has the keys: the grid under it selects and launches nothing
        if( groupOverlay.showing ) {
            event.accepted = groupOverlay.handleKey(event.key);
            return;
        }
        switch( event.key ) {
        case Qt.Key_Left:
            event.accepted = Selection.step(-1, 0, event.isAutoRepeat);
            break;
        case Qt.Key_Right:
            event.accepted = Selection.step(1, 0, event.isAutoRepeat);
            break;
        case Qt.Key_Up:
            event.accepted = Selection.step(0, -1, event.isAutoRepeat);
            break;
        case Qt.Key_Down:
            event.accepted = Selection.step(0, 1, event.isAutoRepeat);
            break;
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Space:
            event.accepted = Selection.launchSelection();
            break;
        }
    }

    states: [
        State {
            name: "hidden"
            AnchorChanges { target: fullLauncher; anchors.top: parent.bottom; anchors.bottom: undefined }
            PropertyChanges { target: fullLauncher; visible: false }
            PropertyChanges { target: fullLauncher; isEditionActive: false; restoreEntryValues: false }
            PropertyChanges { target: flkMouseArea; contentY: 0; restoreEntryValues: false }
        },
        State {
            name: "visible"
            AnchorChanges { target: fullLauncher; anchors.top: parent.top; anchors.bottom: parent.bottom }
            PropertyChanges { target: fullLauncher; visible: true }
        }
    ]

    transitions: [
        Transition {
            to: "visible"
            reversible: true

            SequentialAnimation {
                PropertyAction { target: fullLauncher; property: "visible" }
                // webOS's launcherDuration and curve on the TouchPad
                // (/etc/palm/lunaAnimations.conf): 350 ms InOutQuint, no fade
                AnchorAnimation { easing.type: Easing.InOutQuint; duration: AppTweaks.disableAnimations ? 0 : 350 }
            }
        }
    ]

    // Background of the full launcher
    Image {
        anchors.fill: parent
        source: "../images/launcher/launcher-bg.png"
        fillMode: Image.Tile
        // The artwork is the TouchPad's 180 px tile drawn at 4x: tile it at
        // the size webOS did, not at the size of the file.
        sourceSize: Qt.size(WebOSPx.px(180), WebOSPx.px(180))

        MouseArea {
            anchors.fill: parent
            onClicked: fullLauncher.isEditionActive = false;
        }
    }

    // Background of the tabs row list
    BorderImage {
        border { top: 20; bottom: 20; left: 4; right: 4 }
        source: Qt.resolvedUrl("../images/launcher/tab-bg.png");
        anchors.fill: tabRowList
    }
    Image {
        anchors.top: tabRowList.bottom
        width: tabRowList.width
        height: WebOSPx.px(8)
        source: Qt.resolvedUrl("../images/launcher/tab-shadow.png");
        // Stretched to the strip's height, tiled along it: a sourceSize
        // never enlarges a PNG, so Tile left a phone's strip with the
        // art centred in it, repeated, and bare rows above it.
        fillMode: Image.TileHorizontally
    }

    ListView {
        id: tabRowList
        objectName: "tabRowList"
        anchors.top: parent.top
        width: parent.width
        height: fullLauncher.webOSTabletLayout ? WebOSPx.px(50) : WebOSPx.px(40)
        orientation: ListView.Horizontal

        // A row whose tabs all fit (a tablet) has nothing to scroll to.
        interactive: !draggedLauncherIcon.draggingActive && (scrollingTabs || !fixedWidthTabs)

        // The default layout gives every tab the same width. Where they do not
        // all fit (a phone) the current one sits at the left edge, where the
        // first tab is, whichever tab it is, and the footer lets the last tabs
        // scroll that far too. Where they do fit the row stays where it is.
        readonly property bool fixedWidthTabs: AppTweaks.tabIndicatorNumberTweakValue === "default"
        // A tablet's tabs are as wide as webOS made them: an equal share of the
        // row, but never more than 150 px, so four of them leave the right of
        // the row empty (LunaCE pagetabbar.cpp).
        //
        // A phone's are the TouchPad's 150 px, scrolled rather than shrunk
        // (Lunacy), except that a row with more tabs than fit always shows
        // part of the next one, so it reads as one that scrolls: where 150 px
        // would leave the last tab in view less than 30 % or more than 70 %
        // there, the tabs widen until half of it shows. A 450 px wide phone
        // showed exactly three tabs, nothing to say there were more.
        readonly property real scrollingTabWidth: fullLauncher.webOSTabletLayout
                                                  ? Math.min(width / Math.max(1, count), WebOSPx.px(150))
                                                  : __peekingTabWidth(WebOSPx.px(150))
        function __peekingTabWidth(tab) {
            if (width <= 0 || tab <= 0 || count * tab <= width)
                return tab;
            var inView = width / tab, part = inView - Math.floor(inView);
            if (part >= 0.3 && part <= 0.7)
                return tab;
            return width / (Math.max(1, Math.floor(inView - 0.3)) + 0.5);
        }
        //! How much of the tab beside the current one is kept in view when
        //! the row scrolls to it, so there is still a tab to see beyond it
        readonly property real __tabPeek: scrollingTabs && !fullLauncher.webOSTabletLayout ? 0.5 * scrollingTabWidth : 0
        readonly property bool scrollingTabs: fixedWidthTabs && count * scrollingTabWidth > width

        // Scrolling tabs: the current tab is brought fully into view, no
        // further, in 250 ms InQuad along with the page (Lunacy's phone tab
        // bar). It used to move in step with the pages, the current tab at
        // the left edge, so the whole row slid by a tab at every page.
        highlightRangeMode: scrollingTabs ? ListView.NoHighlightRange : ListView.ApplyRange
        preferredHighlightBegin: 0
        preferredHighlightEnd: tabRowList.width
        NumberAnimation {
            id: tabReveal
            target: tabRowList
            property: "contentX"
            duration: 250
            easing.type: Easing.InQuad
        }
        function reveal(i) {
            if (!scrollingTabs || dragging || flicking || i < 0)
                return;
            var left = originX + i * scrollingTabWidth, right = left + scrollingTabWidth;
            if (i > 0)
                left -= __tabPeek;
            if (i < count - 1)
                right += __tabPeek;
            var to = contentX;
            if (left < contentX)
                to = left;
            else if (right > contentX + width)
                to = right - width;
            to = Math.max(originX, Math.min(to, originX + contentWidth - width));
            if (Math.abs(to - contentX) < 0.5)
                return;
            tabReveal.stop();
            if (AppTweaks.disableAnimations) {
                contentX = to;
                return;
            }
            tabReveal.to = to;
            tabReveal.start();
        }
        // A finger on the row takes it over: the row went on to where
        // reveal() was sending it, under a finger that was dragging it
        onDraggingChanged: if (dragging) tabReveal.stop()
        highlightMoveDuration: AppTweaks.disableAnimations ? 0 : 500
        highlightMoveVelocity: -1

        snapMode: ListView.SnapOneItem

        //Optional arrow indicators
        Image {
            anchors {
                left: parent.left
                leftMargin: Units.gu(0.5)
                verticalCenter: parent.verticalCenter
            }
            source: Qt.resolvedUrl("../images/launcher/dark-arrow-left.png")
            height: Units.gu(2.5)
            fillMode: Image.PreserveAspectFit
            // none in webOS's scrolling tab bar (Lunacy's phone layout)
            visible: !tabRowList.atXBeginning && !fullLauncher.webOSPhoneLayout
            smooth: true
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    tabRowList.currentIndex = tabRowList.currentIndex - 1
                }
            }
        }

        Image {
            anchors {
                right: parent.right
                rightMargin: Units.gu(0.5)
                verticalCenter: parent.verticalCenter
            }
            source: Qt.resolvedUrl(
                        "../images/launcher/dark-arrow-right.png")
            height: Units.gu(2.5)
            fillMode: Image.PreserveAspectFit
            visible: !tabRowList.atXEnd && !fullLauncher.webOSPhoneLayout
            smooth: true
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    tabRowList.currentIndex = tabRowList.currentIndex + 1
                }
            }
        }


        onCurrentIndexChanged: tabContentList.currentIndex = currentIndex;

        Component.onCompleted: {
            tabRowList.positionViewAtBeginning();
        }

        delegate: Button {
            id: tabRowDelegate
            objectName: "launcherTab_" + model.text
            width: tabRowList.fixedWidthTabs ? tabRowList.scrollingTabWidth :
                   AppTweaks.tabIndicatorNumberTweakValue === "all" ? tabRowList.width / tabRowDelegate.ListView.view.count :
                                                                      tabRowList.width / AppTweaks.tabIndicatorNumberTweakValue
            height: tabRowList.height
            checked: tabRowDelegate.ListView.isCurrentItem
            // the raised selected tab covers the dividers at its edges
            z: checked ? 1 : 0
            padding: 0

            // webOS's tab label: Prelude bold, light grey, white when selected
            contentItem: Text {
                text: tabRowDelegate.text
                font.family: "Prelude"
                font.bold: true
                font.pixelSize: WebOSPx.px(16)
                color: tabRowDelegate.checked || tabRowDelegate.highlight ? "#FFFFFF" : "#C8C8C8"
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
            }

            property bool highlight: false

            // The art is the TouchPad's, its slices in TouchPad pixels: drawn
            // at that scale, or its 20 px caps would shrink on a denser screen
            background: Item {
                BorderImage {
                    readonly property string neutralButtonImage: Qt.resolvedUrl("../images/launcher/tab-bg.png");
                    readonly property string neutralButtonImagePressed: Qt.resolvedUrl("../images/launcher/tab-selected-bg.png");
                    readonly property string neutralButtonImageHighlight: Qt.resolvedUrl("../images/launcher/tab-highlight.png");

                    readonly property real unit: WebOSPx.px(1)
                    transformOrigin: Item.TopLeft
                    scale: unit
                    width: parent.width / unit
                    height: parent.height / unit
                    smooth: true
                    property int borderSize: tabRowDelegate.checked ? 20 : 4
                    border { top: 20; bottom: 20; left: borderSize; right: borderSize }
                    source: tabRowDelegate.highlight ? neutralButtonImageHighlight : tabRowDelegate.checked ? neutralButtonImagePressed: neutralButtonImage;
                }
            }

            onClicked: {
                if( tabRowDelegate.held ) return;
                fullLauncher.addTabShown = false;
                tabRowDelegate.ListView.view.currentIndex = index;
            }
            readonly property string title: model.label ? model.label : model.text
            text: AppTweaks.tabTitleCaseTweakValue === "upperCase" ? title.toUpperCase() :
                  AppTweaks.tabTitleCaseTweakValue === "lowerCase" ? title.toLowerCase() : title

            // Held: rename it (LunaCE PageTab's long press, 700 ms here as in
            // Lunacy); the release that ends the hold is not a tap
            property bool held: false
            onPressed: { held = false; if( !fullLauncher.isEditionActive && !draggedLauncherIcon.draggingActive ) tabHold.restart(); }
            onReleased: tabHold.stop()
            onCanceled: tabHold.stop()
            Timer {
                id: tabHold
                interval: 700
                onTriggered: {
                    if( !tabRowDelegate.pressed || tabRowList.moving ) return;
                    tabRowDelegate.held = true;
                    fullLauncher.renameTabAt(index);
                }
            }

            // A divider just inside the left edge of every tab but the first;
            // the selected tab hides its own (LunaCE pagetab.cpp).
            BorderImage {
                x: 0
                transformOrigin: Item.TopLeft
                scale: WebOSPx.px(1)
                height: parent.height / scale
                border { top: 20; bottom: 20 }
                smooth: true
                source: Qt.resolvedUrl("../images/launcher/tab-divider.png");
                visible: index > 0 && !tabRowDelegate.ListView.isCurrentItem
            }
        }

        /*
         * The empty part of the row after the last tab. Held for 650 ms
         * (given up if the finger moves 16 px) it shows a "+" 12 px past the
         * last tab, and a tap on that asks for a new tab's name (LunaCE
         * PageTabBar). A phone's row, which scrolls, gets the room for it.
         */
        footer: Item {
            id: addTabArea
            objectName: "addTabArea"
            readonly property real room: WebOSPx.px(12 + 28 + 8)
            width: !tabRowList.fixedWidthTabs || !fullLauncher.launcherTabConfig.canAddTab ? 0
                 : Math.max(room, tabRowList.width - tabRowList.count * tabRowList.scrollingTabWidth)
            height: tabRowList.height

            MouseArea {
                anchors.fill: parent
                enabled: parent.width > 0 && !fullLauncher.isEditionActive && !draggedLauncherIcon.draggingActive
                property point down
                //! The press that made the "+" appear: its release is no tap on it
                property bool revealedByThisPress: false
                onPressed: function(mouse) {
                    down = Qt.point(mouse.x, mouse.y);
                    revealedByThisPress = false;
                    if( !addButton.contains(mapToItem(addButton, mouse.x, mouse.y)) || !fullLauncher.addTabShown )
                        addHold.restart();
                }
                onPositionChanged: function(mouse) {
                    if( Math.abs(mouse.x - down.x) + Math.abs(mouse.y - down.y) > WebOSPx.px(16) )
                        addHold.stop();
                }
                onReleased: addHold.stop()
                onCanceled: addHold.stop()
                onClicked: function(mouse) {
                    if( fullLauncher.addTabShown && !revealedByThisPress && addButton.contains(mapToItem(addButton, mouse.x, mouse.y)) )
                        fullLauncher.newTab();
                }
                Timer {
                    id: addHold
                    interval: 650
                    onTriggered: {
                        parent.revealedByThisPress = true;
                        fullLauncher.addTabShown = true;
                        tabRowList.positionViewAtEnd();
                    }
                }
            }

            Image {
                id: addButton
                objectName: "addTabButton"
                visible: fullLauncher.addTabShown && parent.width > 0
                x: WebOSPx.px(12)
                width: WebOSPx.px(28)
                height: width
                anchors.verticalCenter: parent.verticalCenter
                // tab-add-icon.png's normal state is its upper half
                source: Qt.resolvedUrl("../images/launcher/tab-add-icon.png")
                sourceClipRect: Qt.rect(0, 0, 32, 32)
                smooth: true
            }
        }

        model: ListModel {
            id: launcherTabsModel

            // ListElement only takes literal values, so fill the model from the
            // tab titles in LauncherTabs.js instead of spelling them out again
            // here. This has to happen while the model is being created, the
            // views below bind to its content already.
            readonly property bool filled: {
                for( var i = 0; i < LauncherTabs.DEFAULT_TABS.length; ++i )
                    append({text: LauncherTabs.DEFAULT_TABS[i], label: ""});
                return true;
            }

            Component.onCompleted: fullLauncher.__syncTabs();
        }
    }
    Button {
        id: tabRowFooter
        width: Units.gu(10)
        height: tabRowList.height * 0.85
        anchors.right: tabRowList.right; anchors.rightMargin: 8
        anchors.verticalCenter: tabRowList.verticalCenter
        visible: fullLauncher.isEditionActive && !draggedLauncherIcon.draggingActive

        LuneOSButton.mainColor: LuneOSButton.blueColor

        background: BorderImage {
            readonly property string doneButtonImage: Qt.resolvedUrl("../images/launcher/edit-button-done.png");
            readonly property string doneButtonImagePressed: Qt.resolvedUrl("../images/launcher/edit-button-done-pressed.png");

            border { top: 10; bottom: 10; left: 10; right: 10 }
            source: tabRowFooter.pressed ? doneButtonImagePressed: doneButtonImage;
        }

        onClicked: {
            fullLauncher.isEditionActive = false;
        }
        text: "DONE"
    }
    /* Drop areas of the row buttons */
    DropArea {
        keys: [ "launcher-app" ] // launcher icons only, not ones off the launch bar
        // drop area on the left side of the grid
        anchors.fill: tabRowList
        onEntered: {
            // Find what index the drag is covering
            var coordsDragInTabRowList = mapToItem(tabRowList, drag.x, drag.y);
            var dragPosition = tabRowList.indexAt(coordsDragInTabRowList.x+tabRowList.contentX, 0);
            if( dragPosition >= 0 ) {
                tabRowList.currentItem.highlight = false;
                tabRowList.currentIndex = dragPosition;
                tabRowList.currentItem.highlight = true;
            }
        }
        onExited: {
            tabRowList.currentItem.highlight = false;
        }
        onPositionChanged: {
            // Find what index the drag is covering
            var coordsDragInTabRowList = mapToItem(tabRowList, drag.x, drag.y);
            var dragPosition = tabRowList.indexAt(coordsDragInTabRowList.x+tabRowList.contentX, 0);
            if( dragPosition >= 0 && dragPosition !==  tabRowList.currentIndex ) {
                tabRowList.currentItem.highlight = false;
                tabRowList.currentIndex = dragPosition;
                tabRowList.currentItem.highlight = true;
            }
        }
    }

    property ListModel commonAppsModel

    // Edges of the page, as webOS drew them: a shadow under the tabs and one
    // over the launch bar painted under the icons, and over the icons a fade
    // where they scroll in under the tabs and out over the launch bar.
    Image {
        anchors { left: parent.left; right: parent.right; bottom: tabContentList.bottom }
        height: WebOSPx.px(8)
        source: Qt.resolvedUrl("../images/launcher/quicklaunch-shadow.png")
        // Stretched to the strip's height, tiled along it: a sourceSize
        // never enlarges a PNG, so Tile left a phone's strip with the
        // art centred in it, repeated, and bare rows above it.
        fillMode: Image.TileHorizontally
    }

    ListView {
        id: tabContentList
        objectName: "tabContentList"
        anchors.top: tabRowList.bottom
        anchors.bottom: parent.bottom
        anchors.bottomMargin: fullLauncher.bottomMargin
        width: fullLauncher.width
        clip: true
        orientation: ListView.Horizontal
        // Don't destroy the delegates. Sized on the panel's long edge, not on
        // the launcher's width: when the screen turns, the view, this buffer
        // and the pages change width one after another, and for a moment the
        // pages were still the old width while the buffer was already the new
        // one, so the last pages fell outside it. A turn to portrait threw
        // away ~1200-1600 items of tab pages, hidden as the launcher was, and
        // built them again - ~0.3 s of the pause before the turn on the
        // sm-t520.
        cacheBuffer: Math.max(Settings.displayWidth, Settings.displayHeight) * tabRowList.model.count

        /*
         * Paging moves as webOS's did (dimensionslauncher.cpp, §3.7 of the
         * Lunacy shell reference), not with Qt's flick physics and snapping:
         * the finger drags the pages, and on release
         * - a flick goes one page on from the page the drag started on, in
         *   OutCubic, for as long as that distance takes at the flick's
         *   speed, 200 to 1200 ms;
         * - anything slower settles on the nearest page in 250 ms InQuad,
         *   which is also how a tap on a tab gets to its page.
         * So the view neither snaps nor keeps its range itself; goToPage()
         * does both.
         */
        snapMode: ListView.NoSnap
        flickableDirection: Flickable.HorizontalFlick

        interactive: !draggedLauncherIcon.draggingActive && !fullLauncher.scrollingStopped

        function pageX(i) { return originX + i * width; }
        //! True while goToPage() itself changes currentIndex
        property bool __pageMoveOwnIndex: false
        function goToPage(i, duration, easingType) {
            i = Math.max(0, Math.min(count - 1, i));
            pageMove.stop();
            __pageMoveOwnIndex = true;
            currentIndex = i;
            __pageMoveOwnIndex = false;
            var to = pageX(i);
            if (AppTweaks.disableAnimations || duration <= 0 || Math.abs(contentX - to) < 0.5) {
                contentX = to;
                return;
            }
            pageMove.to = to;
            pageMove.duration = duration;
            pageMove.easing.type = easingType;
            pageMove.start();
        }
        NumberAnimation {
            id: pageMove
            target: tabContentList
            property: "contentX"
        }
        //! Set when the release was a flick, which settles on its own terms
        property bool __flicked: false
        onFlickStarted: {
            if (fullLauncher.scrollingStopped)
                return;
            var v = horizontalVelocity;
            cancelFlick();
            __flicked = true;
            // Qt calls far slower releases flicks than webOS's recogniser,
            // which wanted 500 TouchPad pixels a second over the last three
            // touch samples (FlickGestureRecognizer.cpp; only the velocity it
            // reports is a third of px/s, not that threshold): anything
            // slower settles on the nearest page. It was 1500, and a swipe of
            // ordinary speed short of half a page bounced back.
            if (Math.abs(v) < WebOSPx.px(500)) {
                goToPage(Math.round((contentX - originX) / width), 250, Easing.InQuad);
                return;
            }
            var from = indexAtDrag >= 0 ? indexAtDrag : currentIndex;
            var target = from + (v > 0 ? 1 : -1);
            target = Math.max(0, Math.min(count - 1, target));
            var distance = Math.abs(pageX(target) - contentX);
            var duration = Math.max(200, Math.min(1200, distance / (Math.abs(v) / 1000)));
            goToPage(target, duration, Easing.OutCubic);
        }
        onDraggingChanged: {
            if (dragging) {
                pageMove.stop();
                __flicked = false;
                if (indexAtDrag < 0)
                    indexAtDrag = currentIndex;
            } else if (!fullLauncher.scrollingStopped) {
                // flickStarted, if this was a flick, comes after this
                Qt.callLater(function() {
                    if (!tabContentList.__flicked && !tabContentList.dragging)
                        tabContentList.goToPage(Math.round((tabContentList.contentX - tabContentList.originX) / tabContentList.width),
                                                250, Easing.InQuad);
                });
            }
        }
        // Keep the current page in view, whole, when the pages change width
        // (the screen turns) or number (the Android tab comes or goes). Once
        // the view has laid its pages out again, not in the handler itself:
        // there originX and the pages' places are still the old ones, and a
        // contentX worked out from them left the view between two pages, or
        // on another page than the current tab's.
        function __keepPage() {
            if (count <= 0 || currentIndex < 0 || dragging)
                return;
            pageMove.stop();
            tabContentList.forceLayout();
            tabContentList.positionViewAtIndex(Math.min(currentIndex, count - 1), ListView.Beginning);
            tabRowList.reveal(currentIndex);
        }
        onWidthChanged: Qt.callLater(__keepPage)
        onCountChanged: Qt.callLater(__keepPage)
        // the view moves its origin as it lays the pages out again, after
        // either of those; goToPage()'s own moves leave it where it is
        onOriginXChanged: if (!pageMove.running) Qt.callLater(__keepPage)
        //! The page when a finger started dragging, until it has come to rest
        property int indexAtDrag: -1
        onMovementEnded: if (!fullLauncher.scrollingStopped) indexAtDrag = -1
        Connections {
            target: fullLauncher
            function onScrollingStoppedChanged() {
                if (fullLauncher.scrollingStopped && tabContentList.indexAtDrag >= 0)
                    Qt.callLater(function() {
                        var i = tabContentList.indexAtDrag;
                        if (i < 0 || i >= tabContentList.count)
                            return;
                        // back to that page in 200 ms OutCubic: a list that
                        // is not interactive does not snap back itself
                        tabContentList.goToPage(i, 200, Easing.OutCubic);
                        tabContentList.indexAtDrag = -1;
                    });
            }
        }

        // Instant on E Ink (AppTweaks.disableAnimations, in goToPage()): a
        // slide is a dozen full-screen greyscale updates, each of which the
        // panel flashes for.
        highlightRangeMode: ListView.NoHighlightRange
        highlightFollowsCurrentItem: false
        onCurrentIndexChanged: {
            tabRowList.currentIndex = currentIndex;
            tabRowList.reveal(currentIndex);
            // A tap on a tab, or an arrow, changes the index: go there as
            // webOS did
            if (!__pageMoveOwnIndex && !dragging)
                goToPage(currentIndex, 250, Easing.InQuad);
            // All tabs share one vertical scroll position: start each tab at
            // its top instead of wherever the previous tab was scrolled to.
            flkMouseArea.contentY = 0;
        }

        model: tabRowList.model

        delegate: Item {
            id: tabContentItem
            width: ListView.view.width
            height: ListView.view.height

            property alias launcherGridView: fullLauncherGridView
            property string tabId: model.text

            GridView {
                id: fullLauncherGridView
                // webOS anchored the grid at the left, not in the middle
                // a phone's is centred, each cell with half its gap either side
                x: fullLauncher.webOSTabletLayout ? fullLauncher.tabletGridLeftMargin
                 : fullLauncher.webOSPhoneLayout ? Math.round((parent.width - width) / 2 + fullLauncher.phoneColumnGap / 2)
                                                  : Math.round((parent.width - width) / 2)
                anchors.top: parent.top
                anchors.topMargin: fullLauncher.webOSTabletLayout ? fullLauncher.tabletGridTopMargin : WebOSPx.px(14)
                width: fullLauncher.webOSTabletLayout ? fullLauncher.tabletColumns * fullLauncher.cellWidth
                     : fullLauncher.webOSPhoneLayout ? fullLauncher.phoneColumns * fullLauncher.cellWidth
                                                      : Math.floor(fullLauncher.width / fullLauncher.cellWidth) * fullLauncher.cellWidth
                height: parent.height - anchors.topMargin
                interactive: !fullLauncher.scrollingStopped
                //! Where it was when a finger started dragging it, until it
                //! has come to rest
                property real yAtDrag: NaN
                onDraggingChanged: if (dragging && isNaN(yAtDrag)) yAtDrag = contentY
                onMovementEnded: if (!fullLauncher.scrollingStopped) yAtDrag = NaN
                Connections {
                    target: fullLauncher
                    function onScrollingStoppedChanged() {
                        if (fullLauncher.scrollingStopped && !isNaN(fullLauncherGridView.yAtDrag))
                            Qt.callLater(function() {
                                if (!isNaN(fullLauncherGridView.yAtDrag))
                                    fullLauncherGridView.contentY = fullLauncherGridView.yAtDrag;
                            });
                    }
                }

                // list of icons, filtered on that tab
                model: TabApplicationModel {
                    id: gridTabModel
                    appsModel: commonAppsModel // one app model for all tab models
                    tabConfig: fullLauncher.launcherTabConfig // one placement config for all tab models
                    launcherTab: tabContentItem.tabId
                    isDefaultTab: tabContentItem.tabId === LauncherTabs.APPS_TAB // apps without any tab indication go to the Apps tab
                    androidTabEnabled: fullLauncher.androidTabEnabled
                }

                Connections {
                    target: commonAppsModel
                    function onAppsModelRefreshed() {
                        gridTabModel.refreshConfig();
                    }
                }

                Connections {
                    target: fullLauncher.launcherTabConfig
                    function onPlacementsChanged() {
                        if( !fullLauncher.__savingGroupChange ) gridTabModel.refreshConfig();
                    }
                    function onGroupsLoaded() {
                        gridTabModel.refreshConfig();
                    }
                }

                delegate: DraggableAppIcon {
                    id: gridIcon
                    objectName: model.id ? "" : "launcherDragPlaceholder"
                    // The drag's placeholder keeps the dragged icon's place empty, as
                    // webOS did, rather than drawing an app with no icon there
                    visible: !!model.id
                    selected: fullLauncher.keyboardSelectionActive && GridView.isCurrentItem
                    modelMembers: model.members ? model.members : ""
                    groupTitleBelowArt: fullLauncher.webOSPhoneLayout
                    groupTarget: fullLauncher.groupTargetId !== "" && fullLauncher.groupTargetId === model.id
                    onOpenGroup: if( !fullLauncher.isEditionActive ) fullLauncher.openGroup(gridIcon)

                    modelTitle: model.title
                    modelIcon: model.icon
                    modelId: model.id
                    modelParams:  LaunchParams.fromModel(model.params)
                    modelIndex: index
                    modelRemovable: !!model.removable
                    modelHideable: false

                    iconWidth: fullLauncher.appIconWidth
                    iconSize: fullLauncher.iconSize

                    cellWidth: fullLauncher.webOSCellWidth
                    cellHeight: fullLauncher.webOSCellHeight
                    tpx: WebOSPx.px(1)
                    iconLift: fullLauncher.webOSTabletLayout ? 11 : 10
                    badgeDx: fullLauncher.webOSTabletLayout ? -50 : -30
                    badgeDy: fullLauncher.webOSTabletLayout ? -50 : -44
                    titleSpacing: fullLauncher.webOSTabletLayout ? WebOSPx.px(2) : WebOSPx.px(4)
                    titlePixelSize: fullLauncher.webOSTabletLayout ? WebOSPx.px(14) : WebOSPx.px(13)
                    titleFontFamily: "Prelude"
                    titleLineHeight: fullLauncher.webOSTabletLayout ? WebOSPx.px(19) : WebOSPx.px(17)
                    elideLongWords: fullLauncher.webOSPhoneLayout

                    editionMode: fullLauncher.isEditionActive

                    width: fullLauncher.cellWidth
                    height: fullLauncher.cellHeight

                    onStartLaunchApplication: (appId, appParams) => {
                        if( !fullLauncher.isEditionActive ) fullLauncher.startLaunchApplication(appId, appParams);
                    }
                    onRemoveAppLauncher: (appId) => {
                        if( fullLauncher.isEditionActive ) fullLauncher.removeApplication(appId);
                    }
                }

                cellWidth: fullLauncher.cellWidth
                cellHeight: fullLauncher.cellHeight

                moveDisplaced: Transition {
                    NumberAnimation { properties: "x, y"; duration: AppTweaks.disableAnimations ? 0 : 200 }
                }

                /* Drop areas of the grid */
                DropArea {
                    keys: [ "launcher-app", "launcher-group" ] // launcher icons only, not ones off the launch bar
                    // drop area on the left side of the grid
                    anchors {
                        top: parent.top; bottom: parent.bottom; left: parent.left
                    }
                    width: Units.gu(1)
                    Timer {
                        id: turnLeftTimer
                        interval: 500; running: false; repeat: false
                        onTriggered: tabContentList.decrementCurrentIndex();
                    }
                    onEntered: {
                        if( tabContentList.currentIndex > 0 )
                            turnLeftTimer.start();
                    }
                    onDropped: {
                    }
                    onExited: turnLeftTimer.stop();

                    Image {
                        anchors.fill: parent
                        visible: turnLeftTimer.running
                        fillMode: Image.TileVertically
                        source: Qt.resolvedUrl("../images/launcher/scroll-tab-left.png")
                    }
                }
                DropArea {
                    keys: [ "launcher-app", "launcher-group" ] // launcher icons only, not ones off the launch bar
                    // drop area on the right side of the grid
                    anchors {
                        top: parent.top; bottom: parent.bottom; right: parent.right
                    }
                    width: Units.gu(1)
                    Timer {
                        id: turnRightTimer
                        interval: 500; running: false; repeat: false
                        onTriggered: tabContentList.incrementCurrentIndex();
                    }
                    onEntered: {
                        if( tabContentList.currentIndex < tabContentList.count-1 )
                            turnRightTimer.start();
                    }
                    onExited: turnRightTimer.stop();

                    Image {
                        anchors.fill: parent
                        visible: turnRightTimer.running
                        fillMode: Image.TileVertically
                        source: Qt.resolvedUrl("../images/launcher/scroll-tab-right.png")
                    }
                }
                DropArea {
                    id: gridDropArea
                    keys: [ "launcher-app", "launcher-group" ] // launcher icons only, not ones off the launch bar
                    // main drop area covering the grid
                    property int placeHolderPosition;
                    anchors {
                        fill: parent
                        margins: Units.gu(1)
                    }
                    onEntered: function(drag) {
                        // a new drag: its speed is measured from here
                        lastDrag = Qt.point(drag.x, drag.y);
                        lastDragAt = Date.now();
                        moveEvents = 0;
                        // Find what index the drag is covering
                        var coordsDragInGridView = mapToItem(fullLauncherGridView, drag.x, drag.y);
                        placeHolderPosition = fullLauncherGridView.indexAt(coordsDragInGridView.x, coordsDragInGridView.y+fullLauncherGridView.contentY);
                        if( placeHolderPosition < 0 )
                        {
                            // if the drag is not yet over an item, put the placeholder at the end
                            placeHolderPosition = gridTabModel.count;
                        }

                        gridTabModel.insert(placeHolderPosition, {title: "", icon: "", id: "", params: "", removable: false, members: ""});
                    }
                    /*
                     * LunaCE's ReorderablePage looks at the layout only while the finger
                     * is all but still (DynamicsSettings): on every fourth move slower than
                     * 1/8 TouchPad px per ms (its Manhattan distance, shifted left by 3,
                     * over the ms since the last one, below 1), or after 60 ms without a
                     * move. An icon carried across the others does not shuffle them, and
                     * the one it is aimed at stays put for it to be dropped onto.
                     */
                    property point lastDrag: Qt.point(0, 0)
                    property real lastDragAt: 0
                    property int moveEvents: 0
                    Timer {
                        id: dragStill
                        interval: 60
                        onTriggered: gridDropArea.sampleDrag()
                    }
                    onPositionChanged: function(drag) {
                        var now = Date.now();
                        var dist = Math.round((Math.abs(drag.x - lastDrag.x) + Math.abs(drag.y - lastDrag.y)) / WebOSPx.px(1));
                        var dt = now - lastDragAt;
                        var slow = dt > 0 && Math.floor(dist * 8 / dt) < 1;
                        lastDrag = Qt.point(drag.x, drag.y);
                        lastDragAt = now;
                        dragStill.stop();
                        if( ++moveEvents >= 4 && slow ) sampleDrag();
                        else dragStill.restart();
                    }
                    function sampleDrag() {
                        moveEvents = 0;
                        if( !drag.source ) return;
                        var coordsDragInGridView = mapToItem(fullLauncherGridView, lastDrag.x, lastDrag.y);
                        // Over the middle of another icon, the drag waits to make a group
                        // rather than moving the placeholder there
                        if( fullLauncher.hoverForGroup(fullLauncherGridView, drag.source, coordsDragInGridView) )
                            return;
                        // Move the placeholder where the drag is
                        var destPlaceHolderPosition = fullLauncherGridView.indexAt(coordsDragInGridView.x, coordsDragInGridView.y+fullLauncherGridView.contentY);
                        if( destPlaceHolderPosition >= 0 && destPlaceHolderPosition < gridTabModel.count &&
                            placeHolderPosition !== destPlaceHolderPosition ) {
                            gridTabModel.move( placeHolderPosition, destPlaceHolderPosition, 1 );
                            placeHolderPosition = destPlaceHolderPosition;
                        }
                    }
                    onExited: {
                        dragStill.stop();
                        fullLauncher.endGroupHover();
                        // The placeholder represents a real data: remove it
                        gridTabModel.remove(placeHolderPosition);
                    }
                    onDropped: function(drop) {
                        dragStill.stop();
                        var groupTarget = fullLauncher.groupTargetId;
                        // The lit icon is where the drag last rested, which is only
                        // looked at while it is nearly still: an icon let go right
                        // after it was carried off again is not dropped onto it
                        if( groupTarget !== "" &&
                            fullLauncher.groupCandidateAt(fullLauncherGridView, drag.source,
                                                          mapToItem(fullLauncherGridView, drop.x, drop.y)) !== groupTarget )
                            groupTarget = "";
                        fullLauncher.endGroupHover();
                        if( groupTarget !== "" && !drag.source.isGroup ) {
                            // onto another icon: the two make a group, or it goes into that group
                            gridTabModel.remove(placeHolderPosition);
                            fullLauncher.dropIntoGroup(gridTabModel, groupTarget, drag.source);
                            return;
                        }
                        // The placeholder represents a real data: remove it
                        gridTabModel.set(placeHolderPosition,
                                 {title : drag.source.modelTitle,
                                   icon: drag.source.modelIcon,
                                   id: drag.source.modelId,
                                   params: LaunchParams.toModel(drag.source.modelParams),
                                   removable: drag.source.modelRemovable,
                                   members: drag.source.modelMembers});
                    }
                }
            }
        }

        Flickable {
            id: flkMouseArea
            anchors { fill: parent }
            flickableDirection: Flickable.VerticalFlick

            interactive: !dragArea.held

            /* Flick speed follows the finger. Qt caps a flick at a fixed
               2500 px/s by default, which on a phone's dense panel is about
               two screens a second: a hard flick moved no faster than a
               moderate one. The ceiling and the slow-down are now in screen
               heights, so they mean the same on every display. */
            maximumFlickVelocity: height * 8
            flickDeceleration: height * 1.5

            /* A long, fast flick is someone heading for the top or the bottom
               of the list: rather than coast part of the way there, go all
               the way. */
            readonly property real fastFlickVelocity: height * 4

            NumberAnimation {
                id: flingToEnd
                target: flkMouseArea
                property: "contentY"
                duration: AppTweaks.disableAnimations ? 0 : 350
                easing.type: Easing.OutCubic
            }

            onFlickStarted: {
                if (Math.abs(verticalVelocity) < fastFlickVelocity || contentHeight <= height * 2)
                    return;
                // A positive velocity is the content heading down the list.
                flingToEnd.to = verticalVelocity > 0 ? originY + contentHeight - height : originY;
                cancelFlick();
                flingToEnd.start();
            }
            // Touching the list again stops it where it is.
            onMovementStarted: flingToEnd.stop()

            // the current page can be missing for a moment, while a tab
            // that was just added makes its own
            readonly property GridView currentGrid: tabContentList.currentItem ? tabContentList.currentItem.launcherGridView : null
            contentHeight: currentGrid ? currentGrid.contentHeight : 0
            contentWidth: currentGrid ? currentGrid.contentWidth : 0

            // bind the Y with the Y of the grid
            Binding {
                target: flkMouseArea.currentGrid
                property: "contentY"
                value: flkMouseArea.contentY
                when: !!flkMouseArea.currentGrid
                restoreMode: Binding.RestoreBinding
            }

            /* Drag area of the grids */
            MouseArea {
                id: dragArea
                anchors { fill: parent }

                drag.target: held ? draggedLauncherIcon : undefined
                drag.axis: (!held) ? Drag.XAxis : Drag.XAndYAxis

                property GridView currentGridView: flkMouseArea.currentGrid

                property bool held: false
                Timer {
                    id: releaseHeld
                    interval: 200; running: false; repeat: false
                    onTriggered: dragArea.held = false;
                }

                propagateComposedEvents: true

                onPressed:  {
                    if( fullLauncher.isEditionActive && !held ) {
                        console.log("=== drag ===");

                        var coordsDragInGridView = mapToItem(currentGridView, mouse.x, mouse.y);
                        var targetItem = currentGridView.itemAt(coordsDragInGridView.x, coordsDragInGridView.y+currentGridView.contentY);

                        if( targetItem )
                        {
                            draggedLauncherIcon.initiateDragWithItem(targetItem, targetItem.x, targetItem.y-currentGridView.contentY);
                            held = true;

                            currentGridView.model.remove(targetItem.modelIndex);

                            draggedLauncherIcon.draggingActive = true;
                        }
                        else
                        {
                            console.log("Couldn't deduce which item was under mouse!");
                        }
                    }
                }
                onPressAndHold: {
                    if( !held ) {
                        console.log("=== drag ===");
                        // move our delegate to the persisted items group

                        var coordsDragInGridView = mapToItem(currentGridView, mouse.x, mouse.y);
                        var targetItem = currentGridView.itemAt(coordsDragInGridView.x, coordsDragInGridView.y+currentGridView.contentY);

                        if( targetItem ) {
                            draggedLauncherIcon.initiateDragWithItem(targetItem, targetItem.x, targetItem.y-currentGridView.contentY);
                            fullLauncher.isEditionActive = true;
                            held = true;

                            currentGridView.model.remove(targetItem.modelIndex);

                            draggedLauncherIcon.draggingActive = true;
                        }
                        else
                        {
                            console.log("Couldn't deduce which item was under mouse!");
                        }
                    }
                }
                onReleased: {
                    if( held && !releaseHeld.running ) {
                        console.log("trigger drop");
                        var dropTarget = draggedLauncherIcon.Drag.target;
                        if( dropTarget && (typeof dropTarget.placeHolderPosition !== "undefined") ) {
                            draggedLauncherIcon.Drag.drop();
                        }
                        else {
                            // Dropped on the launch bar, the app is put there as
                            // well; it goes back to its place in the grid too.
                            // The hold that started the drag also turned on edit
                            // mode; the grid was not edited, so end it again.
                            if( dropTarget && dropTarget.acceptsLauncherApps ) {
                                draggedLauncherIcon.Drag.drop();
                                fullLauncher.isEditionActive = false;
                            }
                            else
                                console.log("no drop target, resetting drag source");
                            currentGridView.model.insert(draggedLauncherIcon.modelIndex,
                                                {title : draggedLauncherIcon.modelTitle,
                                                 icon: draggedLauncherIcon.modelIcon,
                                                 id: draggedLauncherIcon.modelId,
                                                 params: LaunchParams.toModel(draggedLauncherIcon.modelParams),
                                                 removable: draggedLauncherIcon.modelRemovable,
                                                 members: draggedLauncherIcon.modelMembers});
                        }

                        draggedLauncherIcon.draggingActive = false;
                        releaseHeld.start();
                    }
                }
            }
        }

        DraggableAppIcon {
            id: draggedLauncherIcon

            iconWidth: fullLauncher.appIconWidth
            iconSize: fullLauncher.iconSize

            cellWidth: fullLauncher.webOSCellWidth
            cellHeight: fullLauncher.webOSCellHeight
            tpx: WebOSPx.px(1)
            iconLift: fullLauncher.webOSTabletLayout ? 11 : 10
            badgeDx: fullLauncher.webOSTabletLayout ? -50 : -30
            badgeDy: fullLauncher.webOSTabletLayout ? -50 : -44
            titleSpacing: fullLauncher.webOSTabletLayout ? WebOSPx.px(2) : WebOSPx.px(4)
            titlePixelSize: fullLauncher.webOSTabletLayout ? WebOSPx.px(14) : WebOSPx.px(13)
            titleFontFamily: "Prelude"
            titleLineHeight: fullLauncher.webOSTabletLayout ? WebOSPx.px(19) : WebOSPx.px(17)
            elideLongWords: fullLauncher.webOSPhoneLayout
            groupTitleBelowArt: fullLauncher.webOSPhoneLayout

            editionMode: fullLauncher.isEditionActive

            width: fullLauncher.cellWidth
            height: fullLauncher.cellHeight

            visible: draggingActive

            function initiateDragWithItem(targetItem, atX, atY) {
                draggedLauncherIcon.modelTitle = targetItem.modelTitle
                draggedLauncherIcon.modelIcon = targetItem.modelIcon
                draggedLauncherIcon.modelId = targetItem.modelId
                draggedLauncherIcon.modelParams = targetItem.modelParams
                draggedLauncherIcon.modelIndex = targetItem.modelIndex
                draggedLauncherIcon.modelRemovable = targetItem.modelRemovable
                draggedLauncherIcon.modelHideable = false
                draggedLauncherIcon.modelMembers = targetItem.modelMembers

                draggedLauncherIcon.x = atX;
                draggedLauncherIcon.y = atY;
            }
        }
    }

    Image {
        anchors { left: parent.left; right: parent.right; top: tabContentList.top }
        height: WebOSPx.px(10)
        source: Qt.resolvedUrl("../images/launcher/launcher-scrollfade-top.png")
        // Stretched to the strip's height, tiled along it: a sourceSize
        // never enlarges a PNG, so Tile left a phone's strip with the
        // art centred in it, repeated, and bare rows above it.
        fillMode: Image.TileHorizontally
    }
    Image {
        anchors { left: parent.left; right: parent.right; bottom: tabContentList.bottom }
        height: WebOSPx.px(20)
        source: Qt.resolvedUrl("../images/launcher/launcher-scrollfade-bottom.png")
        // Stretched to the strip's height, tiled along it: a sourceSize
        // never enlarges a PNG, so Tile left a phone's strip with the
        // art centred in it, repeated, and bare rows above it.
        fillMode: Image.TileHorizontally
    }

    // ls2 management
    property QtObject lunaNextLS2Service: LunaService {
        id: lunaNextLS2Service
        name: "com.webos.surfacemanager.cardshell"
    }
    // ls2 launchPoint removal
    function removeApplication(id) {
        console.log("Removing app " + id);
        fullLauncher.lunaNextLS2Service.call("luna://com.webos.appInstallService/remove",
            JSON.stringify({"id": id}), handleRemoveAppReply, handleRemoveAppError)
    }
    // A refusal, by the bus or by appinstalld, is a reply: the error callback
    // only hears of a call that could not be sent.
    function handleRemoveAppReply(message) {
        if (JSON.parse(message.payload).returnValue !== true)
            handleRemoveAppError(message.payload);
    }
    function handleRemoveAppError(message) {
        console.warn("Could not remove application: " + message);
    }

    GroupOverlay {
        id: groupOverlay
        objectName: "groupOverlay"
        anchors.fill: parent
        tpx: WebOSPx.px(1)
        onLaunchMember: (appId, appParams) => fullLauncher.startLaunchApplication(appId, appParams)
        onPopOutMember: (appId) => fullLauncher.popOutOfGroup(appId)
        onRenameRequested: {
            tabNameDialog.groupId = groupOverlay.groupId;
            tabNameDialog.show("Rename Group", groupOverlay.name, false, true);
        }
    }

    TabNameDialog {
        id: tabNameDialog
        objectName: "tabNameDialog"
        anchors.fill: parent
        tpx: WebOSPx.px(1)
        //! The tab being renamed, "" for a new one
        property string tabId: ""
        //! Or the group being renamed
        property string groupId: ""
        onDismissed: groupId = ""
        onAccepted: function(name) {
            var config = fullLauncher.launcherTabConfig;
            if( groupId !== "" ) {
                fullLauncher.renameGroup(groupId, name);
                return;
            }
            if( tabId === "" ) {
                if( config.addTab(name) !== "" )
                    tabRowList.currentIndex = launcherTabsModel.count - 1;
            }
            else
                config.renameTab(tabId, name);
        }
        onDeleteRequested: fullLauncher.deleteTab(tabId)
    }
}
