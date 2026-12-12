/*
 * Copyright (C) 2014-2016 Christophe Chapuis <chris.chapuis@gmail.com>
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
import QtQml.Models 2.1

import WebOSCoreCompositor 1.0 

import LunaNext.Common 0.1
import WebOSCompositorBase 1.0
import LuneOS.Service 1.0

import "../Utils"

ListModel {
    id: mergedModel
    dynamicRoles: true

    signal addBannerNotification(var notif);
    signal removeBannerNotification(var notif);
    // A dashboard window came in: the area showing the list shows its icon.
    signal dashboardAdded();

    /*
     * There is one of this, CardsArea's, and the notification area that is
     * up shows it: the phone's, above the gesture area, or the tablet's, in
     * the status bar - whichever Settings' Notifications page chose for the
     * way the screen is held (NotificationLayout). It outlives them: a toast
     * comes in from notificationmgr only once, and a dashboard window when it
     * is mapped, so an area made later with a list of its own would have
     * neither - the toasts and dashboards up at the time would be gone from
     * the screen, though they were still there.
     */
    // CardsArea's compositor: its surfaceModel, and closeWindow for a dashboard
    property var compositorInstance: null
    readonly property int dashboardCardFixedHeight: Units.gu(5.6)

    function getToastIdFromNotif(notifObject) {
        return notifObject.sourceId+"-"+notifObject.timestamp;
    }

    /*
     * The minimized bar shows one icon per application and icon, however many
     * entries have it. Legacy drew an icon per dashboard window, and Messaging
     * kept every new message in a single dashboard, so it was one icon there;
     * here Messaging posts one notificationmgr toast per message, and a busy
     * evening became a row of identical icons. An application whose entries
     * name different icons - Messaging's protocols, each its own stack with
     * its account's icon - shows each of them once. Tapping an icon still
     * opens the list with every entry in it.
     */
    // Open the app a notification is for, as a tap on its entry or its banner
    // does. notificationmgr wraps the toast's onclick as launchParams =
    // {id, params}; the app gets the inner params, not the whole envelope, so
    // it sees the same parameters the toast's creator provided. Never out of
    // First Use (held). Whether an app was launched: a toast with nothing to
    // open, a banner of "light" status text among them, launches none.
    function launchFromNotification(notifObject) {
        if (held)
            return false;
        var lp = notifObject && notifObject.action && notifObject.action.launchParams;
        if (!lp || !lp.id)
            return false;
        launcherInstance.launchApplication(lp.id, lp.params || lp);
        return true;
    }

    function iconKeyOf(appKey, icon) {
        return appKey + "\n" + (icon || "");
    }

    function firstIndexOfIcon(iconKey) {
        for( var i=0; i<mergedModel.count; ++i ) {
            if( mergedModel.get(i).iconKey === iconKey )
                return i;
        }
        return -1;
    }

    property IconPathServices iconPathServices: IconPathServices {}
    property NotificationService notificationService: NotificationService {}

    /*
     * Set during First Use. A toast that arrives then is kept in heldToasts:
     * no banner, no sound, no entry in the list and no LED, so there is
     * nothing to tap that would launch an application and take the user out
     * of First Use - the update service's "System update available" opens
     * Settings, a message opens Messaging. Nothing is lost: once First Use is
     * over, whatever notificationmgr still has comes in (see releaseHeld()).
     */
    property bool held: false
    property var heldToasts: []

    onHeldChanged: if (!held) releaseHeld()

    /*
     * The toasts held during First Use, as they would have come in, less the
     * banner of each: a row of banners, each with its sound, for messages that
     * may be minutes old is no way to finish setting up a phone. A sticky toast
     * goes into the list, where it waits as any other does. One that is not
     * sticky ("light", or no type at all) is nothing but its banner, so it
     * still gets that one.
     */
    function releaseHeld() {
        var toasts = heldToasts;
        heldToasts = [];
        for (var i = 0; i < toasts.length; ++i)
            addToast(toasts[i], !isSticky(toasts[i]));
    }

    /*
     * A dashboard whose page swipes its own layers: Enyo 1's (enyo.Dashboard,
     * as Email's), which says how many it has in LuneOS_dashLayers. With more
     * than one, the drag is the page's, so that only the top layer goes and
     * the rest stays, as on legacy webOS; the shell's swipe would take it and
     * slide the whole window. With one left, the shell slides the dashboard as
     * a whole, as it does any other.
     */
    function swipesOwnLayers(window) {
        return !!window && !!window.windowProperties &&
               Number(window.windowProperties["LuneOS_dashLayers"]) > 1;
    }

    /*
     * A dashboard that draws its own bar, and says so in LuneOS_dashOwnBar:
     * Enyo 1's on a phone, whose page draws the pills of the entry itself (one
     * for the icon, one per layer), as they slide with its layers. The bar
     * drawn behind other dashboards would show round its pills.
     */
    function drawsOwnBar(window) {
        return !!window && !!window.windowProperties &&
               window.windowProperties["LuneOS_dashOwnBar"] === "true";
    }

    /*
     * Whether the lock screen lists the entries (LockScreenDashboards), as
     * LunaSysMgr's LockWindow drew the dashboards over the wallpaper. A
     * dashboard window can be in one place only, so while this holds the
     * lock screen's rows hold the windows, and the notification area's rows,
     * hidden behind the lock screen, take them back once it no longer does.
     */
    property bool onLockScreen: false

    /*
     * Whether a dashboard may be used from the lock screen: the alarm's
     * snooze and dismiss. Its application asked for that with
     * {clickableWhenLocked: true} in the window attributes, as
     * DashboardWebApp read it from the stage arguments. The engine lowercases
     * the whole window.open features string, so WAM hands it on as
     * LuneOS_clickablewhenlocked, as AlertWindowsArea reads it. A tap on any
     * other entry does nothing there, as in LockWindow, which sent clicks on
     * to a dashboard only when it was clickable while locked.
     */
    function clickableWhenLocked(window) {
        return !!window && !!window.windowProperties &&
               String(window.windowProperties["LuneOS_clickablewhenlocked"]) === "true";
    }

    // A notification is a toast that is not "light": it goes in the list too.
    function isSticky(notifObject) {
        return !!notifObject.type && notifObject.type !== "light";
    }

    /*
     * Toasts are listed in groups, as legacy webOS listed dashboards: one
     * entry per group, showing the newest toast, with the count badged on its
     * icon once there is more than one.
     *
     * On legacy the app chose the groups, by putting notifications in one
     * dashboard window or another: Email had one per account, Messaging one
     * for all messages. Here a group is an app's toasts with the same groupId,
     * which the app can pass to createToast; an app that passes none gets one
     * group, as Messaging had.
     *
     * toastGroups maps a group's key to its toasts, oldest first, as the
     * toast model's rows: those are live, so a repeat that notificationmgr's
     * client writes over a row in place (see removeToastEntry) is followed.
     * The entries in this model are what is listed; a key with no entry is
     * left over and taken as empty. An entry's belowNotifObject is the toast
     * under its newest, which a swipe of the top layer uncovers (see
     * NotificationItem), or null.
     */
    property var toastGroups: ({})

    function groupKeyOf(notifObject) {
        return (notifObject.sourceId || notifObject.ownerId || "") + "\n" + (notifObject.groupId || "");
    }

    function indexOfGroup(groupKey) {
        for (var i = 0; i < mergedModel.count; ++i) {
            if (mergedModel.get(i).notifType === "notification" &&
                mergedModel.get(i).groupKey === groupKey)
                return i;
        }
        return -1;
    }

    function addToast(notifObject, withBanner) {
        if (withBanner)
            addBannerNotification(notifObject);

        if (!isSticky(notifObject))
            return;

        var key = groupKeyOf(notifObject);
        var row = indexOfGroup(key);
        if (row < 0) {
            toastGroups[key] = [notifObject];
            mergedModel.append({"notifType": "notification",
                                "appKey": notifObject.sourceId || notifObject.ownerId || "",
                                "iconKey": iconKeyOf(notifObject.sourceId || notifObject.ownerId || "",
                                                     notifObject.iconUrl || notifObject.iconPath),
                                "groupKey": key,
                                "groupCount": 1,
                                "window": null,
                                "notifObject": notifObject,
                                "belowNotifObject": null,
                                "notifHeight": dashboardCardFixedHeight});
        } else {
            toastGroups[key].push(notifObject);
            mergedModel.setProperty(row, "notifObject", notifObject);
            mergedModel.setProperty(row, "belowNotifObject", toastGroups[key][toastGroups[key].length - 2]);
            mergedModel.setProperty(row, "groupCount", toastGroups[key].length);
        }
    }

    /*
     * Drives the notification LED off the same toast model. It lives here
     * rather than in CardShell so that it shares this model's
     * NotificationService, whose subscription to notificationmgr is made per
     * instance; there is one of this model, and so one of the LED.
     */
    property NotificationLed notificationLed: NotificationLed {
        notificationModel: notificationService.toastModel
        held: mergedModel.held
    }
    property Connections toastsListModelCnx: Connections {
        target: notificationService.toastModel
        // the signal itemAdded is declared in C++, without a qmltype declaration,
        // so QML isn't able to guess the name of the signal argument.
        // Rows come and go several at a time too (the toasts already waiting
        // when the shell starts, several withdrawn at once): every one of
        // first to last is taken, not only the last. A row left out of a
        // removal stayed in its group after it had gone, and its entry
        // showed nothing.
        function onRowsInserted(index, first, last) {
            for (var row = first; row <= last; ++row)
                toastInserted(notificationService.toastModel.get(row));
        }
        function onRowsAboutToBeRemoved(index, first, last) {
            for (var row = first; row <= last; ++row)
                toastRemoved(notificationService.toastModel.get(row));
        }
    }
    function toastInserted(notifObject) {
        if (mergedModel.held) {
            // A copy: the row is the model's, and the model may go on
            // changing it while the toast waits.
            heldToasts = heldToasts.concat([JSON.parse(JSON.stringify(notifObject))]);
            return;
        }

        // Banner in all cases but a replayed one; also in the list unless it
        // is "light"
        addToast(notifObject, !isReplayed(notifObject));
    }
    /*
     * A toast that was on screen before the shell restarted. notificationmgr
     * keeps the ones nobody has closed and hands them to a shell that
     * subscribes again, marked so: they go back in the list as they were,
     * with no banner and no sound for something the user has already seen
     * and heard.
     */
    function isReplayed(notifObject) {
        return !!notifObject && notifObject.replayed === true;
    }
    function toastRemoved(notifObject) {
        let toastId = getToastIdFromNotif(notifObject);

        // The banner popup is a separate model, so removing the sticky
        // entry below is not enough: a banner still on screen when its
        // toast is withdrawn would sit there until its own timer expired.
        removeBannerNotification(notifObject);
        removeToastEntry(toastId);
        // Withdrawn before First Use was over: it no longer comes in then.
        heldToasts = heldToasts.filter(function(entry) {
            return getToastIdFromNotif(entry) !== toastId;
        });
    }
    // Takes one toast out of its group, if it is still listed: the group's
    // entry then shows the newest of the rest, or goes once none are left.
    // Both the user closing it and notificationmgr withdrawing it end up here,
    // in either order, so finding nothing is normal.
    function removeToastEntry(toastId) {
        for( var i=0; i<mergedModel.count; ++i ) {
            var entry = mergedModel.get(i);
            if (entry.notifType !== "notification")
                continue;
            var toasts = toastGroups[entry.groupKey] || [];
            for (var j = 0; j < toasts.length; ++j) {
                if (getToastIdFromNotif(toasts[j]) !== toastId)
                    continue;
                toasts.splice(j, 1);
                if (toasts.length === 0) {
                    delete toastGroups[entry.groupKey];
                    mergedModel.remove(i);
                } else {
                    mergedModel.setProperty(i, "notifObject", toasts[toasts.length - 1]);
                    mergedModel.setProperty(i, "belowNotifObject", toasts.length > 1 ? toasts[toasts.length - 2] : null);
                    mergedModel.setProperty(i, "groupCount", toasts.length);
                }
                return;
            }
        }
    }

    property WindowModel listDashboardsModel : WindowModel {
        surfaceSource: mergedModel.compositorInstance ? mergedModel.compositorInstance.surfaceModel : null
        acceptFunction: "filter"

        function filter(surfaceItem) {
            // TBC: is this check correct ?
            return (surfaceItem.type === "_WEBOS_WINDOW_TYPE_FLOATING" /* && windowProperties["LuneOS_window"] === "dashboard" */);
        }

        onRowsInserted: (index, first, last) => {
            var window = listDashboardsModel.get(last);
            window.visible = false;

            // Handle dashboards with custom height
            var dashHeight = 0;
            if( window.windowProperties && window.windowProperties.hasOwnProperty("LuneOS_dashheight") )
            {
                //If the provide it in GridUnits we need to make sure we deal with it properly.
                if( window.windowProperties.hasOwnProperty("LuneOS_metrics") && window.windowProperties["LuneOS_metrics"]==="units")
                {
                    dashHeight = Units.gu(window.windowProperties["LuneOS_dashheight"]);
                }
                //Provided in normal pixels, convert to device pixels
                else
                {
                    dashHeight = Units.length(window.windowProperties["LuneOS_dashheight"]);
                }
            }
            if( dashHeight<=0 ) dashHeight = dashboardCardFixedHeight;

            mergedModel.append({"notifType": "dashboard",
                                // the roles a toast's entry has: a view follows only
                                // the roles the model's first row came with
                                "groupKey": "",
                                "groupCount": 1,
                                "appKey": window.appId || "",
                                "iconKey": iconKeyOf(window.appId || "",
                                                     window.windowProperties && window.windowProperties.LuneOS_icon),
                                "window": window,
                                "notifObject": null,
                                "belowNotifObject": null,
                                "notifHeight": dashHeight});
            mergedModel.dashboardAdded();
        }
        onRowsAboutToBeRemoved: (index, first, last) => {
            var window = listDashboardsModel.get(last);
            for( var i=0; i<mergedModel.count; ++i ) {
                if( mergedModel.get(i).window && mergedModel.get(i).window === window ) {
                    mergedModel.remove(i);
                    break;
                }
            }
        }
    }

    property Component notificationItemDelegate: Component {
        NotificationItem {
            id: notificationItem

            property var notifObject: loaderNotifObject;
            property var expiryDiff: notifObject ? notifObject.schedule.expire*1000 - Date.now() : 0;
            // The lock screen's copy of an entry: the notification area's,
            // still there behind it, closes the toast when it expires.
            readonly property bool lockScreenRow: typeof loaderOnLockScreen !== "undefined" && !!loaderOnLockScreen

            signal clicked()
            signal closed()
            // Swiped away from its icon: every toast of the group goes.
            signal closedAll()

            Timer {
                id: expiryTimer
                objectName: "expiryTimer"
                interval: Math.max(5000, Math.min(expiryDiff, 2000000000 /*never exceed max int32 value*/))
                repeat: false
                running: !notificationItem.lockScreenRow
                onTriggered: notificationItem.closed()
            }

            title: notifObject.title || notifObject.message
            body: notifObject.message
            // The group's size; the areas' loaders pass it, a bare loader
            // (as in some tests) shows a single toast.
            count: typeof loaderGroupCount !== "undefined" ? loaderGroupCount : 1
            pressed: tapArea.pressed
            pressX: tapArea.mouseX
            // A group's top layer slides on its own (see SwipeableNotification).
            layerOffset: typeof loaderLayerOffset !== "undefined" ? loaderLayerOffset : 0
            property var belowObject: typeof loaderBelowNotifObject !== "undefined" ? loaderBelowNotifObject : null
            belowTitle: belowObject ? (belowObject.title || belowObject.message || "") : ""
            belowBody: belowObject ? (belowObject.message || "") : ""

            /*
             * The entry is a group's, and shows its newest toast: when one
             * joins the group or the newest goes, the model hands the loader
             * another toast, and the item takes that one up as it took up the
             * first.
             */
            property var liveNotifObject: loaderNotifObject
            property bool _completed: false
            onLiveNotifObjectChanged: {
                if (_completed && liveNotifObject)
                    takeUp(liveNotifObject);
            }

            function takeUp(live) {
                iconPathServices.setIconUrlOrDefault(live.iconPath, live.sourceId, function(resolvedUrl) { notificationItem.iconUrl = resolvedUrl; });
                // work on a copy, to avoid warning when model is destroyed
                notifObject = JSON.parse(JSON.stringify(live));
                if (!lockScreenRow)
                    expiryTimer.restart();
            }

            Component.onCompleted: {
                takeUp(loaderNotifObject);
                _completed = true;
            }

            onClosed: {
                // The id of the toast as it is now. A toast that repeats the
                // last one (same source, message and type) overwrites that row
                // in place with its own timestamp, and the copy taken above
                // still has the old one: closing by it closed nothing, and the
                // entry could not be swiped away. The copy is only for once
                // the row has gone.
                var live = loaderNotifObject;
                var toastId = getToastIdFromNotif(live && live.timestamp !== undefined ? live : notifObject);
                notificationLunaService.call(
                            "luna://com.webos.notification/closeToast",
                            JSON.stringify({"toastId": toastId}), undefined, onCloseNotifError);

                // By id, not by row: this item is built from a component that
                // lives here, outside the list's delegate, so it has no model
                // index. remove(undefined) removed row 0 as well.
                removeToastEntry(toastId);
            }

            MouseArea {
                id: tapArea
                anchors.fill: parent
                onClicked: {
                    // A tap only opens the app. On legacy webOS the shell
                    // never took a dashboard away for a tap - it went when
                    // slid away or when its app closed it - and a group's
                    // tap took its newest toast out from under the user.
                    mergedModel.launchFromNotification(notificationItem.notifObject);
                }
            }

            onClosedAll: {
                var live = loaderNotifObject && loaderNotifObject.timestamp !== undefined ? loaderNotifObject : notifObject;
                // A copy: removeToastEntry takes them out of the group.
                var toasts = (toastGroups[groupKeyOf(live)] || []).slice();
                for (var i = 0; i < toasts.length; ++i) {
                    var toastId = getToastIdFromNotif(toasts[i]);
                    notificationLunaService.call(
                                "luna://com.webos.notification/closeToast",
                                JSON.stringify({"toastId": toastId}), undefined, onCloseNotifError);
                    removeToastEntry(toastId);
                }
            }

            function onCloseNotifError(message) {
                console.warn("Failed to close toast: " + message);
            }

        }
    }
    property Component dashboardDelegate: Component {
        Item {
            id: dashboardItem

            property Item dashboardWindow: loaderWindow;
            property QtObject compositorInstance: loaderCompositorInstance;

            signal clicked()
            signal closed()
            // Swiped away from its icon: the window goes with all its layers.
            signal closedAll()
            onClosedAll: closed()

            // On the lock screen's list or on the notification area's (see
            // onLockScreen): only the row where the window is to be shows it.
            readonly property bool lockScreenRow: typeof loaderOnLockScreen !== "undefined" && !!loaderOnLockScreen
            readonly property bool ownsWindow: lockScreenRow === mergedModel.onLockScreen
            onOwnsWindowChanged: if (ownsWindow) takeWindow()

            onWidthChanged: if (dashboardWindow && dashboardWindow.parent === dashboardItem)
                                dashboardWindow.changeSize(Qt.size(dashboardItem.width, dashboardItem.height));

            function takeWindow() {
                if (!dashboardWindow)
                    return;
                dashboardWindow.parent = dashboardItem;

                /* This resizes only the quick item which contains the child surface but
                 * doesn't really resize the client window */
                dashboardWindow.anchors.fill = dashboardItem;
                dashboardWindow.visible = true;

                /* Resize the real client window to have the right size: the lock
                 * screen's rows and the notification area's are not as wide */
                dashboardWindow.changeSize(Qt.size(dashboardItem.width, dashboardItem.height));
            }

            // Behind the window, which Component.onCompleted parents here and
            // so stacks on top. Shows through a transparent dashboard window.
            NotificationBar {
                anchors.fill: parent
                visible: !NotificationLayout.tabletStyle && !mergedModel.drawsOwnBar(dashboardItem.dashboardWindow)
                // A tall dashboard (dashHeight) keeps a standard entry's corners.
                cornerHeight: Units.gu(5.6)
            }

            Component.onCompleted: if (ownsWindow) takeWindow()
            // Not once it is another entry's: when the list moves to the other
            // area, the new one may have taken the window before this goes,
            // and so may the lock screen's or the notification area's.
            Component.onDestruction: {
                if( dashboardWindow && dashboardWindow.parent === dashboardItem ) dashboardWindow.visible = false;
            }

            onClosed: {
                dashboardWindow.visible = false;
                compositorInstance.closeWindow(dashboardWindow); // this will take care of removing the card from mergedModel
                dashboardWindow = null;
            }
        }
    }

    /*
     * Whether the display is told a banner is up ("banner-activated"), which
     * lights it from off until the banner goes, when it returns to the state
     * it had.
     *
     * True while the list holds a notification. A dashboard window does not
     * count: an application may keep one up for as long as it likes, and
     * raising it is not news. The music player shows its dashboard while the
     * device is locked and takes it away on unlock; when that counted, locking
     * lit the display, which unlocked a device without a passcode, which took
     * the dashboard away and turned the display off and locked again - on and
     * off every second and a half until the power key was pressed.
     */
    property bool bannerShowing: false
    onBannerShowingChanged: {
        displayService.call("luna://com.palm.display/control/alert",
                            JSON.stringify({"status": bannerShowing ? "banner-activated" : "banner-deactivated"}),
                            undefined,
                            function(message) { console.log("Failed to call display service: " + message); });
    }
    onCountChanged: {
        var showing = false;
        for (var i = 0; i < mergedModel.count && !showing; i++)
            showing = (mergedModel.get(i).notifType === "notification");
        bannerShowing = showing;
    }
    property LunaService notificationLunaService: LunaService {
        name: "com.webos.surfacemanager.cardshell"
    }
    property LunaService displayService: LunaService {
        name: "com.webos.surfacemanager.cardshell"
    }
}
