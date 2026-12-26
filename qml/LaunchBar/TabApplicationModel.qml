import QtQuick 2.0
import LunaNext.Common 0.1

import "LauncherTabs.js" as LauncherTabs

ListModel {
    id: tabAppsModel

    // The apps of all tabs: one LunaSysAPI.ApplicationModel the launcher shares,
    // which also tells each tab when to refresh (FullLauncher). A model of its
    // own here would be one more listener asking SAM for the whole list at every
    // change, built even when the launcher hands this one in.
    property ListModel appsModel

    // The placements the user made themselves, shared by all tabs. A ListModel
    // cannot hold a Connections, so it is the launcher that calls refreshConfig()
    // whenever this changes.
    property LauncherTabConfig tabConfig

    property string launcherTab
    property bool isDefaultTab: false
    property bool androidTabEnabled: false

    onAndroidTabEnabledChanged: refreshConfig();

    property bool __alive: true
    Component.onDestruction: __alive = false

    Component.onCompleted: {
        // Read the default tab configuation file
        var xhr = new XMLHttpRequest;
        if( !Settings.isTestEnvironment ) {
            xhr.open("GET", Qt.resolvedUrl("/etc/palm/default-launcher-page-layout.json"));
        }
        else {
            xhr.open("GET", Qt.resolvedUrl("../Tests/default-launcher-page-layout.json"));
        }
        // the tab, and this model with it, can be gone by the time the file
        // has been read (a tab the user deletes): then there is nothing to fill
        var self = tabAppsModel;
        xhr.onreadystatechange = function() {
            if( xhr.readyState === XMLHttpRequest.DONE ) {
                if( !self || !self.__alive )
                    return;
                var fullDefaultConfig = JSON.parse(xhr.responseText);
                _defaultTabConfig = [];

                var iItem;
                for( var iTab in fullDefaultConfig ) {
                    if( fullDefaultConfig[iTab].title === launcherTab.toLowerCase() ) {
                        for( iItem in fullDefaultConfig[iTab].items ) {
                            _defaultTabConfig.push( fullDefaultConfig[iTab].items[iItem] );
                        }
                    }
                    else {
                        for( iItem in fullDefaultConfig[iTab].items ) {
                            _defaultTabExclConfig.push( fullDefaultConfig[iTab].items[iItem] );
                        }
                    }
                }
                refreshConfig();
            }
        }
        xhr.send();
    }

    property var _defaultTabConfig: []
    property var _defaultTabExclConfig: []

    // refreshes the tab configuration
    function refreshConfig() {
        // For every app of appsModel, decide whether it belongs on this tab.
        // A placement the user made themselves wins, then the tab rules of
        // LauncherTabs.js, then the default configuration file. What none of
        // them mentions ends up on the default tab.
        tabAppsModel.clear();
        if( !appsModel )
            return;
        var unsortedAppsArray = [];
        var nbApps = appsModel.count;
        // everything the configuration does not order goes after the default elements
        var unorderedPos = nbApps + _defaultTabConfig.length + 1;
        for( var i = 0; i < nbApps; ++i ) {
            var appObj = appsModel.get(i);
            var posInTab = -1;
            var placement = !!tabConfig ? tabConfig.placementOf(appObj.id) : undefined;

            if( placement !== undefined ) {
                // the user dragged that app somewhere: honour it, wherever that is
                if( placement.tab === launcherTab ) posInTab = placement.pos;
            }
            else {
                var ruleTab = LauncherTabs.tabForApp(appObj.id, androidTabEnabled, appObj.category);
                if( ruleTab.length > 0 ) {
                    if( ruleTab === launcherTab ) posInTab = unorderedPos;
                }
                else {
                    var posInDefaultTab = _defaultTabConfig.indexOf(appObj.id + "_default");
                    if( posInDefaultTab >= 0 ) {
                        // put it at the end of the list
                        posInTab = nbApps + posInDefaultTab;
                    }
                    else if( isDefaultTab && _defaultTabExclConfig.indexOf(appObj.id + "_default")<0 ) {
                        // put it at the very end of the list, after default elements
                        posInTab = unorderedPos;
                    }
                }
            }

            if( posInTab >= 0 ) {
                unsortedAppsArray.push( {pos: posInTab, appObj: appObj} );
            }
        }
        // sort the positions, and what shares the same position by title
        unsortedAppsArray.sort(function(a,b){
            if( a.pos !== b.pos ) return a.pos - b.pos;
            return String(a.appObj.title).localeCompare(String(b.appObj.title));
        });
        // fill the model
        for( var j = 0; j < unsortedAppsArray.length; ++j ) {
            tabAppsModel.append(unsortedAppsArray[j].appObj);
        }
    }
}
