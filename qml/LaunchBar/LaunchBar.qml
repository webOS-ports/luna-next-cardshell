/*
 * Copyright (C) 2013 Christophe Chapuis <chris.chapuis@gmail.com>
 * Copyright (C) 2013 Simon Busch <morphis@gravedo.de>
 * Copyright (C) 2014-2016 Herman van Hazendonk <github.com@herrie.org>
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
import QtQuick.Layouts 1.0
import QtQml.Models 2.2
import LuneOS.Service 1.0
import LunaNext.Common 0.1
import WebOSCompositorBase 1.0

import "../LunaSysAPI" as LunaSysAPI
import "../AppTweaks"

Item {
    id: launchBarItem

    // See AppTweaks.disableAnimations: instant on an E Ink panel.
    readonly property int animationDuration: AppTweaks.disableAnimations ? 0 : 150
    // Showing and hiding the bar: webOS's quickLaunchDuration and
    // quickLaunchFadeDuration (lunaAnimations.conf), both OutCubic.
    readonly property int slideDuration: AppTweaks.disableAnimations ? 0 : 350
    readonly property int fadeDuration: AppTweaks.disableAnimations ? 0 : 200

    /*
     * A tablet's bar is webOS 3's quick launch bar (LunaCE quicklaunchbar.cpp,
     * layoutsettings.cpp), in TouchPad pixels turned into this screen's by
     * tpx(): 100 px tall, 64 px icons whose centres sit 54 px below its top,
     * level with the launcher button's.
     */
    readonly property bool webOSTabletLayout: Settings.tabletUi
    function tpx(v) { return Units.gu(v / 10); }
    readonly property real iconCentreOffset: webOSTabletLayout ? tpx(54) - height / 2 : 0


    property ListModel appsModel

    Connections {
        target: appsModel
        function onAppsModelRefreshed () {
            launchBarItem.refreshConfig();
        }
    }

    signal startLaunchApplication(string appId, var appParams)
    signal toggleLauncherDisplay

    state: "visible"
    anchors.bottom: parent.bottom

    property real launcherBarIconSize: webOSTabletLayout ? tpx(64) : launchBarItem.height * 0.7;

    //! Apps the bar holds at most; the launcher button takes one more slot.
    readonly property int maxIcons: Settings.tabletUi ? 5 : 4

    /*!
     * Width of one app's slot, each icon centred in its own, when the bar
     * shows n of them.
     *  - Phone: the apps and the launcher button share the bar in equal
     *    slots, so the gaps between all of them - the button included - are
     *    the same.
     *  - Tablet: as webOS 3 laid it out (LunaSysMgr QuickLaunchBar): the
     *    launcher button is centred one icon width in from the right edge,
     *    and the apps share the bar up to 31 px left of the button's centre.
     */
    function slotWidthFor(n) {
        if (Settings.tabletUi)
            return (launchBarItem.width - launchBarItem.launcherBarIconSize - tpx(31)) / Math.max(n, 1);
        return launchBarItem.width / (n + 1);
    }

    //! Width of one slot as the bar is now, with the open place for an app
    //! from the launcher counted as a slot.
    readonly property real slotWidth: slotWidthFor(launchBarListView.count + (launcherAppDropArea.gapIndex >= 0 ? 1 : 0))

    //! slotWidth as drawn: when a place opens for an app from the launcher,
    //! or closes again, the icons slide to their new spacing rather than
    //! jumping to it.
    property real shownSlotWidth: slotWidth
    Behavior on shownSlotWidth {
        enabled: launcherAppDropArea.containsDrag
        NumberAnimation { duration: launchBarItem.animationDuration; easing.type: Easing.OutQuad }
    }

    states: [
        State {
            name: "hidden"
            AnchorChanges { target: launchBarItem; anchors.top: parent.bottom; anchors.bottom: undefined }
            PropertyChanges { target: launchBarItem; opacity: 0 }
            PropertyChanges { target: launchBarItem; visible: false }
        },
        State {
            name: "visible"
            AnchorChanges { target: launchBarItem; anchors.top: undefined; anchors.bottom: parent.bottom }
            PropertyChanges { target: launchBarItem; opacity: 1 }
            PropertyChanges { target: launchBarItem; visible: true }
        }
    ]

    transitions: [
        Transition {
            to: "hidden"

            ParallelAnimation {
                AnchorAnimation { easing.type: Easing.OutCubic; duration: launchBarItem.slideDuration }
                SequentialAnimation {
                    NumberAnimation { property: "opacity"; easing.type: Easing.OutCubic; duration: launchBarItem.fadeDuration }
                    PauseAnimation { duration: launchBarItem.slideDuration - launchBarItem.fadeDuration }
                }
            }
            PropertyAction { property: "visible" }
        },
        Transition {
            to: "visible"

            SequentialAnimation {
                PropertyAction { property: "visible" }
                ParallelAnimation {
                    AnchorAnimation { easing.type: Easing.OutCubic; duration: launchBarItem.slideDuration }
                    NumberAnimation { property: "opacity"; easing.type: Easing.OutCubic; duration: launchBarItem.fadeDuration }
                }
            }
        }
    ]

    // background of the quick launch bar: webOS's translucent tile on a tablet
    // The art is 105 TouchPad pixels tall, of which the bar shows the top.
    // Stretched to that height rather than given it as a sourceSize, which
    // never enlarges a PNG: on a denser screen than the TouchPad's it would
    // have been tiled at its own size, over and over down the bar.
    Item {
        anchors.fill: launchBarItem
        visible: launchBarItem.webOSTabletLayout
        clip: true
        Image {
            width: parent.width
            height: launchBarItem.tpx(105)
            source: "../images/launcher/quicklaunch-bg.png"
            fillMode: Image.TileHorizontally
            horizontalAlignment: Image.AlignLeft
        }
    }
    Rectangle {
        anchors.fill: launchBarItem
        visible: !launchBarItem.webOSTabletLayout
        opacity: 0.2
        gradient: Gradient {
            GradientStop { position: 0.0; color: "grey" }
            GradientStop { position: 1.0; color: "white" }
        }
    }

  /*
    // list of icons
    DraggableAppIconDelegateModel {
        id: launcherListModel
        // list of icons
        model: ListModel { }

        dragParent: fullLauncher
        dragAxis: Drag.XAxis
        iconWidth: launchBarItem.launcherBarIconSize
        iconSize: launchBarItem.launcherBarIconSize

        onStartLaunchApplication: launchBarItem.startLaunchApplication(appId, "");
        onSaveCurrentLayout: saveCurrentLayout();
    }
*/
    // list of icons
    DelegateModel {
        id: launcherListModel
        model: ListModel {
        }
        delegate:
            Item {
                id: launcherIconDelegate

                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                anchors.verticalCenterOffset: launchBarItem.iconCentreOffset
                height: launcherIcon.height
                width: launchBarItem.shownSlotWidth

                // The icons after the place an app from the launcher would go
                // in move aside, leaving that place open.
                property real shift: launcherAppDropArea.gapIndex >= 0 && index >= launcherAppDropArea.gapIndex ? 1 : 0
                Behavior on shift { NumberAnimation { duration: launchBarItem.animationDuration; easing.type: Easing.OutQuad } }
                transform: Translate { x: launcherIconDelegate.shift * launchBarItem.shownSlotWidth }

                LaunchableAppIcon {
                    id: launcherIcon

                    anchors {
                        horizontalCenter: parent.horizontalCenter
                        verticalCenter: parent.verticalCenter
                    }

                    appIcon: model.icon
                    appId: model.appId

                    iconSize: launchBarItem.launcherBarIconSize
                    width: launchBarItem.launcherBarIconSize

                    // Dragged up out of the bar, the icon is on its way off it.
                    readonly property bool outOfBar: dragArea.held && y + height / 2 < 0
                    // An app from the launcher hovering over this one would take its place.
                    readonly property bool toBeReplaced: launcherAppDropArea.replaceIndex === index
                    opacity: outOfBar ? 0.5 : (toBeReplaced ? 0.25 : 1)
                    scale: toBeReplaced ? 0.8 : 1
                    Behavior on opacity { NumberAnimation { duration: launchBarItem.animationDuration } }
                    Behavior on scale { NumberAnimation { duration: launchBarItem.animationDuration } }

                    Drag.active: dragArea.held
                    Drag.source: launcherIconDelegate
                    Drag.keys: [ "launchbar-icon" ]
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2

                    glow: dragArea.held

                    onStartLaunchApplication: (appId) => { launchBarItem.startLaunchApplication(appId, {}); }

                    states: State {
                        when: dragArea.held
                        ParentChange { target: launcherIcon; parent: launchBarItem }
                        AnchorChanges {
                            target: launcherIcon
                            anchors { horizontalCenter: undefined; verticalCenter: undefined }
                        }
                    }
                }

                MouseArea {
                    id: dragArea
                    anchors { fill: parent }

                    // Sideways to reorder, upwards to take the icon off the bar.
                    drag.target: held ? launcherIcon : undefined
                    drag.axis: Drag.XAndYAxis

                    property bool held: false

                    propagateComposedEvents: true
                    onPressAndHold: held = true;
                    onReleased: {
                        if (!held)
                            return;
                        var removing = launcherIcon.outOfBar;
                        held = false;

                        var ids = launchBarItem.currentLayout();
                        if (removing)
                            ids.splice(ids.indexOf(model.appId), 1);
                        launchBarItem.applyLayout(ids);
                    }
                }

            }
    }

    /*!
     * Reorders the bar while one of its icons is dragged along it: the icon
     * goes to whichever slot the drag is over. The slot comes from the drag's
     * position on the bar rather than from a drop area on each icon - those
     * slide while the others make room, pass back under the finger, and send
     * the icon back where it came from.
     */
    DropArea {
        anchors.fill: launchBarItem
        keys: [ "launchbar-icon" ]

        function follow(drag) {
            var to = Math.max(0, Math.min(launchBarListView.count - 1, Math.floor(drag.x / launchBarItem.slotWidth)));
            var from = drag.source.DelegateModel.itemsIndex;
            if (from !== to)
                launcherListModel.items.move(from, to);
        }

        onEntered: (drag) => follow(drag)
        onPositionChanged: (drag) => follow(drag)
    }

    /*!
     * Takes an app dragged out of the full launcher, and shows where it will
     * land before it is let go:
     *  - with a slot to spare, the icons move aside and leave an open place
     *    for it, and it goes in there;
     *  - on a full bar, the app it is over fades and shrinks: that is the one
     *    it replaces;
     *  - an app already on the bar moves to the slot it is dropped on.
     * The app stays in the launcher grid either way, as it did on webOS.
     */
    DropArea {
        id: launcherAppDropArea
        anchors.fill: launchBarItem
        keys: [ "launcher-app" ]

        // What FullLauncher checks before calling Drag.drop() on the bar.
        readonly property bool acceptsLauncherApps: true

        //! Where the hovering app would go in, the icons from there on
        //! moving aside; else -1.
        property int gapIndex: -1
        //! The app on a full bar the hovering app would replace; else -1.
        property int replaceIndex: -1
        //! The slot an app already on the bar would move to; else -1.
        property int moveIndex: -1

        function clear() {
            gapIndex = -1;
            replaceIndex = -1;
            moveIndex = -1;
        }

        // Works the three out from the drag's place on the bar. Each is found
        // on a grid that stays put while it is shown - the open place counts
        // as a slot of its own - so the preview does not jump back and forth
        // under the finger.
        function follow(drag) {
            var appId = drag.source ? drag.source.modelId : "";
            var count = launchBarListView.count;
            var ids = launchBarItem.currentLayout();
            clear();
            if (!appId)
                return;

            if (ids.indexOf(appId) !== -1) {
                var slot = launchBarItem.slotWidthFor(count);
                moveIndex = Math.max(0, Math.min(count - 1, Math.floor(drag.x / slot)));
            }
            else if (count < launchBarItem.maxIcons) {
                var withGap = launchBarItem.slotWidthFor(count + 1);
                gapIndex = Math.max(0, Math.min(count, Math.floor(drag.x / withGap)));
            }
            else {
                var full = launchBarItem.slotWidthFor(count);
                replaceIndex = Math.max(0, Math.min(count - 1, Math.floor(drag.x / full)));
            }
        }

        onEntered: (drag) => follow(drag)
        onPositionChanged: (drag) => follow(drag)
        onExited: clear()
        onDropped: (drop) => {
            var appId = drop.source ? drop.source.modelId : "";
            var gap = gapIndex, replace = replaceIndex, move = moveIndex;
            clear();
            if (!appId)
                return;

            var ids = launchBarItem.currentLayout();
            if (move >= 0) {
                ids.splice(ids.indexOf(appId), 1);
                ids.splice(move, 0, appId);
            }
            else if (gap >= 0) {
                ids.splice(gap, 0, appId);
            }
            else if (replace >= 0) {
                ids[replace] = appId;
            }
            else {
                return;
            }
            launchBarItem.applyLayout(ids);
        }
    }

    RowLayout {
        id: launcherRow

        visible: false
        anchors.fill: launchBarItem
        spacing: 0

        ListView {
            id: launchBarListView
            Layout.fillWidth: false
            Layout.preferredHeight: launchBarItem.height
            // With room left for the open place an app from the launcher is
            // shown going into.
            Layout.preferredWidth: launchBarItem.shownSlotWidth * (count + (launcherAppDropArea.gapIndex >= 0 ? 1 : 0))
            Layout.alignment: Qt.AlignVCenter | Qt.AlignLeft

            spacing: 0

            orientation: ListView.Horizontal
            interactive: false
            model: launcherListModel

            moveDisplaced: Transition {
                NumberAnimation { properties: "x"; duration: AppTweaks.disableAnimations ? 0 : 200 }
            }
        }

        // The launcher button: on a phone in a slot of its own like any app,
        // on a tablet centred one icon width in from the right edge.
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: launchBarItem.height
            Layout.alignment: Qt.AlignVCenter | Qt.AlignRight

            Item {
                id: appsIcon

                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: launchBarItem.iconCentreOffset
                x: Settings.tabletUi ? parent.width - 1.5 * width : (parent.width - width) / 2
                width: launchBarItem.launcherBarIconSize
                height: launchBarItem.launcherBarIconSize
                clip: launchBarItem.webOSTabletLayout

                // webOS's button is a sprite: normal on top, pressed below
                Image {
                    visible: launchBarItem.webOSTabletLayout
                    width: parent.width
                    height: 2 * parent.height
                    y: appsIconMouseArea.pressed ? -parent.height : 0
                    source: "../images/launcher/quicklaunch-button-launcher.png"
                    sourceSize: Qt.size(width, height)
                }
                Image {
                    visible: !launchBarItem.webOSTabletLayout
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectFit
                    source: "../images/empty-launcher.png"
                }

                MouseArea {
                    id: appsIconMouseArea
                    anchors.fill: parent
                    onClicked: launchBarItem.toggleLauncherDisplay()
                }
            }
        }
    }

    property QtObject lunaNextLS2Service: LunaService {
        id: lunaNextLS2Service
        name: "com.webos.surfacemanager.cardshell"
    }
    function __handleDBError(message) {
        console.log("Could not fulfill DB operation : " + message)
    }

    function __queryDB(action, params, handleResultFct) {
        lunaNextLS2Service.call("luna://com.palm.db/" + action, JSON.stringify(params),
                  handleResultFct, __handleDBError)
    }

    /*!
     * The arrangement the user made, as app ids in order, or null while there
     * is none (then the bar follows /etc/palm/default-dock-positions.json).
     * The bar is rebuilt from this whenever the apps model refreshes, so it
     * has to be kept here: rebuilding from the defaults alone threw away
     * whatever the user had set up the next time an app was installed or the
     * shell restarted.
     */
    property var _savedLayout: null

    /*!
     * The db8 rows that store ids as the bar's arrangement. An emptied bar
     * still needs a row: with none at all, the next start finds nothing saved
     * and brings the default icons back. It gets one marker row with no appId,
     * which layoutFromRows() reads back as an empty arrangement.
     */
    function layoutRows(ids) {
        var rows = [];
        for( var i=0; i<ids.length; ++i ) {
            rows.push({_kind: "org.webosports.lunalauncher:1",
                       pos: i,
                       appId: ids[i]});
        }
        if( rows.length === 0 )
            rows.push({_kind: "org.webosports.lunalauncher:1", pos: -1, appId: ""});
        return rows;
    }

    //! The arrangement stored in rows, as app ids in order; [] for an emptied
    //! bar, null when nothing is stored.
    function layoutFromRows(rows) {
        if( !rows || !rows.length )
            return null;
        var objs = rows.slice();
        objs.sort(function(a, b) { return a.pos - b.pos; });
        return objs.filter(function(obj) { return !!obj.appId; })
                   .map(function(obj) { return obj.appId; });
    }

    function __quickLaunchBarDBResult(message) {
        var result = JSON.parse(message.payload);
        var layout = layoutFromRows(result && result.results);

        if( layout !== null ) {
            _savedLayout = layout;
            refreshConfig();
        }
    }

    //! The app ids on the bar, in the order shown.
    function currentLayout() {
        var ids = [];
        for( var i=0; i<launcherListModel.items.count; ++i )
            ids.push(launcherListModel.items.get(i).model.appId);
        return ids;
    }

    //! The bar's apps in its order with their names, for the quick launch:
    //! [{ appId, icon, title }]. Copies, so a later change to either model
    //! leaves them as they were.
    function quickLaunchItems() {
        var items = [];
        for( var i=0; i<launcherListModel.items.count; ++i ) {
            var entry = launcherListModel.items.get(i).model;
            var title = "";
            for( var j=0; j<appsModel.count; ++j ) {
                var app = appsModel.get(j);
                if( app.id === entry.appId ) {
                    title = app.title;
                    break;
                }
            }
            items.push({ "appId": entry.appId, "icon": String(entry.icon), "title": title });
        }
        return items;
    }

    //! Makes ids the bar's arrangement: remembers it, stores it, shows it.
    function applyLayout(ids) {
        _savedLayout = ids;
        saveCurrentLayout(ids);
        // Not from inside the handler of a delegate that is about to go.
        Qt.callLater(refreshConfig);
    }

    function saveCurrentLayout(ids) {
        if( Settings.isTestEnvironment ) return;

        // first, clean up the DB
        __queryDB("del",
                  {query:{from:"org.webosports.lunalauncher:1"}},
                  function (message) {});

        // and put the new arrangement in it
        __queryDB("put", {objects: layoutRows(ids)}, function (message) {});
    }

    Component.onCompleted: {
        // fill the listModel statically
        // Read the default dock positions configuation file
        var xhr = new XMLHttpRequest;
        if( !Settings.isTestEnvironment ) {
            xhr.open("GET", Qt.resolvedUrl("/etc/palm/default-dock-positions.json"));
        }
        else {
            xhr.open("GET", Qt.resolvedUrl("../Tests/default-dock-positions.json"));
        }
        xhr.onreadystatechange = function() {
            if( xhr.readyState === XMLHttpRequest.DONE ) {
                var launchBarConfig = JSON.parse(xhr.responseText);
                _defaultLaunchBarConfig = [];

                var iItem;
                var deviceType = Settings.tabletUi ? "tablet" : "phone";
                for ( var iType in launchBarConfig){
                    if(launchBarConfig[iType].type === deviceType)
                    {
                        for( iItem in launchBarConfig[iType].items ) {
                            _defaultLaunchBarConfig.push(launchBarConfig[iType].items[iItem]);
                        }
                    }
                }
                refreshConfig();
            }
        }
        xhr.send();
        // Read the db8 configuration: the db schema the following:
        // appId: string
        if( !Settings.isTestEnvironment ) {
            __queryDB("find",
                      {query:{from:"org.webosports.lunalauncher:1", orderBy: "pos", limit: launchBarItem.maxIcons}},
                      __quickLaunchBarDBResult);
        }
        launcherRow.visible = true;
    }
    property var _defaultLaunchBarConfig: []

    // refreshes the quick launcher configuration: the saved arrangement if
    // there is one, the default one otherwise, using the apps model's icons so
    // they are always up to date
    function refreshConfig() {
        launcherListModel.model.clear();

        var order = _savedLayout;
        if( !order ) {
            order = _defaultLaunchBarConfig.map(function(launchPointId) {
                return launchPointId.replace(/_default$/, "");
            });
        }

        for( var j = 0; j < order.length; ++j ) {
            for( var i = 0; i < appsModel.count; ++i ) {
                var appObj = appsModel.get(i);
                if( appObj.id === order[j] ) {
                    launcherListModel.model.append({appId: appObj.id, icon: appObj.icon});
                    break;
                }
            }
        }
    }
}
