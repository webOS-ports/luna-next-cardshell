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
import LunaNext.Common 0.1
import LuneOS.Service 1.0

/*
 * The launcher placements the user made themselves, shared by every tab.
 *
 * They live in db8 as org.webosports.lunalaunchertab:1 objects:
 *   appId: string
 *   tab: string
 *   pos: int
 *
 * This is read once for all tabs rather than once per tab, so a tab can tell
 * "this app was placed somewhere else" from "this app was never placed", which
 * is what keeps an app the user dragged out of a tab from coming back into it.
 *
 * It also keeps the tabs the user made and the names they gave tabs (webOS CE's
 * tab editing, LunaCE pagetabbar.cpp and dimensionslauncher.cpp), as
 * org.webosports.lunalaunchertabs:1 objects:
 *   tabId: string    a built-in tab's title ("Apps"), or "usertab_..." for one
 *                    the user added
 *   label: string    the name shown, "" for a built-in tab's own
 *   pos: int         the order of the user's tabs, after the built-in ones
 *   user: bool       added by the user, so it can be deleted
 *
 * A tab is always known by its tabId, never its name, so renaming one leaves
 * the placements on it where they are.
 *
 * And the app groups (webOS CE's launcher folders, LunaCE groupicon.cpp), as
 * org.webosports.lunalaunchergroups:1 objects:
 *   groupId: string  "group_...", placed on a tab like an app, by the
 *                    org.webosports.lunalaunchertab objects above
 *   name: string
 *   members: [string] the app ids in it, in order; they have no placement
 *                    of their own while they are in it
 */
QtObject {
    id: launcherTabConfig

    // appId -> { tab: string, pos: int }. Reassigned as a whole on every
    // change, so that bindings and onPlacementsChanged fire.
    property var placements: ({})

    function placementOf(appId) {
        return placements[appId];
    }

    //! At most this many tabs, the four built-in ones included (LunaCE
    //! PageTabBar MaxTabs); the Android tab is not counted, it is optional
    readonly property int maxTabs: 6
    readonly property int builtInTabCount: 4

    //! The tabs the user added, in order: [{ tabId, label }]. Reassigned as a
    //! whole on every change.
    property var userTabs: []
    //! tabId -> the name the user gave a built-in tab
    property var labels: ({})

    readonly property bool canAddTab: builtInTabCount + userTabs.length < maxTabs

    function labelOf(tabId) {
        for (var i = 0; i < userTabs.length; ++i)
            if (userTabs[i].tabId === tabId)
                return userTabs[i].label;
        return labels[tabId] || "";
    }

    //! groupId -> { name: string, members: [appId] }. Reassigned as a whole on
    //! every change. A change does not rebuild the tabs by itself: the launcher
    //! saves its layout straight after, and that does (see FullLauncher).
    property var groups: ({})
    //! LunaCE reorderablepage.cpp: a new group's name
    readonly property string defaultGroupName: "Group"

    //! The group an app is in, or ""
    function groupOf(appId) {
        for (var g in groups)
            if (groups[g].members.indexOf(appId) >= 0)
                return g;
        return "";
    }
    function isGroup(id) {
        return String(id).indexOf("group_") === 0;
    }

    function __copyGroups() {
        var copy = {};
        for (var g in groups)
            copy[g] = { name: groups[g].name, members: groups[g].members.slice() };
        return copy;
    }

    //! Two apps make a new group (dropped onto targetId); its id
    function makeGroup(targetId, droppedId) {
        var copy = __copyGroups();
        var groupId = "group_" + Date.now().toString(36) + Math.floor(Math.random() * 1e9).toString(36);
        copy[groupId] = { name: defaultGroupName, members: [targetId, droppedId] };
        groups = copy;
        __persistGroups();
        return groupId;
    }
    function addToGroup(groupId, appId) {
        var copy = __copyGroups();
        if (!copy[groupId] || copy[groupId].members.indexOf(appId) >= 0)
            return;
        copy[groupId].members.push(appId);
        groups = copy;
        __persistGroups();
    }
    //! Takes an app out of its group; a group left with one member is no
    //! more (LunaCE README: it dissolves). The members left, in order.
    function removeFromGroup(groupId, appId) {
        var copy = __copyGroups();
        if (!copy[groupId])
            return [];
        var members = copy[groupId].members.filter(function(m) { return m !== appId; });
        if (members.length < 2)
            delete copy[groupId];
        else
            copy[groupId].members = members;
        groups = copy;
        __persistGroups();
        return members;
    }
    function renameGroup(groupId, name) {
        name = String(name).trim();
        var copy = __copyGroups();
        if (!copy[groupId] || name.length === 0)
            return;
        copy[groupId].name = name;
        groups = copy;
        __persistGroups();
    }

    function isUserTab(tabId) {
        return String(tabId).indexOf("usertab_") === 0;
    }

    function renameTab(tabId, label) {
        label = String(label).trim();
        if (label.length === 0)
            return;
        if (isUserTab(tabId)) {
            var tabs = userTabs.slice();
            for (var i = 0; i < tabs.length; ++i)
                if (tabs[i].tabId === tabId)
                    tabs[i] = { tabId: tabId, label: label };
            userTabs = tabs;
        }
        else {
            var newLabels = {};
            for (var k in labels)
                newLabels[k] = labels[k];
            newLabels[tabId] = label;
            labels = newLabels;
        }
        __persistTabs();
    }

    //! A new, empty tab at the end (LauncherObject::createUserTab); its tabId
    function addTab(label) {
        label = String(label).trim();
        if (!canAddTab || label.length === 0)
            return "";
        var tabId = "usertab_" + Date.now().toString(36) + Math.floor(Math.random() * 1e9).toString(36);
        userTabs = userTabs.concat([{ tabId: tabId, label: label }]);
        __persistTabs();
        return tabId;
    }

    //! Takes a tab the user added away. Its apps are the caller's to move
    //! first (LauncherObject::deleteUserTab sends them to the first tab).
    function removeTab(tabId) {
        if (!isUserTab(tabId))
            return;
        userTabs = userTabs.filter(function(t) { return t.tabId !== tabId; });
        __persistTabs();
    }

    /*
     * Replace the layout of the given tabs at once, and persist it.
     * layouts is an array of { tab: string, appIds: [string] }.
     *
     * All tabs are handed over in one call on purpose: saving them one by one
     * would make each save refresh the tab models, so a tab that had not saved
     * yet would rebuild itself from a half-updated configuration and lose the
     * app that was just dragged into it.
     */
    function setLayouts(layouts) {
        var newPlacements = {};
        var rewritten = {};
        var i, j;

        for (i = 0; i < layouts.length; ++i)
            rewritten[layouts[i].tab] = true;

        // keep the placements of the tabs we are not rewriting
        for (var appId in placements) {
            if (!rewritten[placements[appId].tab])
                newPlacements[appId] = placements[appId];
        }

        for (i = 0; i < layouts.length; ++i) {
            for (j = 0; j < layouts[i].appIds.length; ++j)
                newPlacements[layouts[i].appIds[j]] = { tab: layouts[i].tab, pos: j };
        }

        placements = newPlacements;

        if (!Settings.isTestEnvironment)
            __persist(layouts);
    }

    Component.onCompleted: {
        if (Settings.isTestEnvironment) return;

        __queryDB("find",
                  {query: {from: "org.webosports.lunalaunchertab:1",
                           orderBy: "pos", desc: false}},
                  __handleFindResult);
        __queryDB("find",
                  {query: {from: "org.webosports.lunalaunchertabs:1",
                           orderBy: "pos", desc: false}},
                  __handleTabsResult);
        __queryDB("find",
                  {query: {from: "org.webosports.lunalaunchergroups:1"}},
                  __handleGroupsResult);
    }

    function __handleGroupsResult(message) {
        var result = JSON.parse(message.payload);
        var newGroups = {};
        if (result && result.results) {
            for (var i = 0; i < result.results.length; ++i) {
                var obj = result.results[i];
                if (obj.groupId && obj.members && obj.members.length >= 2)
                    newGroups[obj.groupId] = { name: obj.name || defaultGroupName, members: obj.members };
            }
        }
        groups = newGroups;
        groupsLoaded();
    }
    //! The groups were read from db8: the tabs rebuild themselves with them
    signal groupsLoaded()

    function __persistGroups() {
        if (Settings.isTestEnvironment)
            return;
        var objects = [];
        for (var g in groups)
            objects.push({ _kind: "org.webosports.lunalaunchergroups:1", groupId: g, name: groups[g].name, members: groups[g].members });
        __replaceAll("org.webosports.lunalaunchergroups:1", objects);
    }

    function __handleTabsResult(message) {
        var result = JSON.parse(message.payload);
        var tabs = [], newLabels = {};
        if (result && result.results) {
            for (var i = 0; i < result.results.length; ++i) {
                var obj = result.results[i];
                if (obj.user)
                    tabs.push({ tabId: obj.tabId, label: obj.label });
                else if (obj.label)
                    newLabels[obj.tabId] = obj.label;
            }
        }
        labels = newLabels;
        userTabs = tabs.slice(0, maxTabs - builtInTabCount);
    }

    //! The whole tab list goes at once: it is a handful of objects
    function __persistTabs() {
        if (Settings.isTestEnvironment)
            return;
        var objects = [];
        for (var k in labels)
            objects.push({ _kind: "org.webosports.lunalaunchertabs:1", tabId: k, label: labels[k], pos: -1, user: false });
        for (var i = 0; i < userTabs.length; ++i)
            objects.push({ _kind: "org.webosports.lunalaunchertabs:1", tabId: userTabs[i].tabId, label: userTabs[i].label, pos: i, user: true });
        __replaceAll("org.webosports.lunalaunchertabs:1", objects);
    }

    function __handleFindResult(message) {
        var result = JSON.parse(message.payload);
        var newPlacements = {};

        if (result && result.results) {
            for (var i = 0; i < result.results.length; ++i) {
                var obj = result.results[i];
                newPlacements[obj.appId] = { tab: obj.tab, pos: obj.pos };
            }
        }

        placements = newPlacements;
    }

    function __persist(layouts) {
        var objects = [];

        for (var i = 0; i < layouts.length; ++i) {
            // first, clean up what db8 still has for that tab
            __queryDB("del",
                      {query: {from: "org.webosports.lunalaunchertab:1",
                               where: [ {prop: "tab", op: "=", val: layouts[i].tab} ]}},
                      function (message) {});

            for (var j = 0; j < layouts[i].appIds.length; ++j) {
                objects.push({_kind: "org.webosports.lunalaunchertab:1",
                              pos: j,
                              tab: layouts[i].tab,
                              appId: layouts[i].appIds[j]});
            }
        }

        if (objects.length > 0)
            __queryDB("put", {objects: objects}, function (message) {});
    }

    // db8 management
    property QtObject lunaNextLS2Service: LunaService {
        id: lunaNextLS2Service
        name: "com.webos.surfacemanager.cardshell"
    }

    function __handleDBError(message) {
        console.log("Could not fulfill DB operation : " + message)
    }

    /*
     * Replaces every object of a kind by the ones given: all of them are
     * deleted, then these are put. One such write of a kind at a time - a
     * second one asked for meanwhile waits for the first, or its delete would
     * run before the first's put, and db8 would be left with both sets (a group
     * that was dissolved back again). Of several that wait, only the last counts.
     */
    property var __writes: ({})
    function __replaceAll(kind, objects) {
        var write = __writes[kind];
        if (write && write.busy) {
            write.next = objects;
            return;
        }
        write = __writes[kind] = { busy: true, next: null };
        var done = function() {
            var next = write.next;
            write.busy = false;
            write.next = null;
            if (next !== null)
                __replaceAll(kind, next);
        };
        var failed = function(message) {
            __handleDBError(message);
            done();
        };
        __dbCall("del", {query: {from: kind}}, function(message) {
            if (objects.length > 0)
                __dbCall("put", {objects: objects}, done, failed);
            else
                done();
        }, failed);
    }
    //! The call to db8; a property, so that a test can stand in for it
    property var __dbCall: function(action, params, succeeded, failed) {
        lunaNextLS2Service.call("luna://com.palm.db/" + action, JSON.stringify(params), succeeded, failed);
    }

    function __queryDB(action, params, handleResultFct) {
        lunaNextLS2Service.call("luna://com.palm.db/" + action, JSON.stringify(params),
                                handleResultFct, __handleDBError)
    }
}
