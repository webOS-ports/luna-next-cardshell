/*
 * Copyright (C) 2015-2016 Christophe Chapuis <chris.chapuis@gmail.com>
 * Copyright (C) 2016 Herman van Hazendonk <github.com@herrie.org>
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
import QtMultimedia 6.3
import LuneOS.Service 1.0
import LunaNext.Common 0.1

import "NotificationSound.js" as NotificationSound

Item {
    id: bannerItemsPopups
    // A banner as the tablet's status bar shows one, sliding in on the right,
    // or as the phone's ticker over the gesture area: which area it is in.
    property bool tablet: Settings.tabletUi
    property string color: tablet? "transparent" : "black";

    property ListModel popupModel: ListModel {
        id: bannerItemsModel
        // A toast held during First Use comes in as a plain copy, any other as
        // the toast model's own row. Without dynamicRoles the first of them
        // fixes the type of "object", and every one of the other kind after it
        // is stored as undefined: a blank banner, until the shell restarts.
        dynamicRoles: true
    }

    // What a tapped banner opens its app through (NotificationsMergedModel's
    // launchFromNotification). Unset, a banner is not tappable.
    property var mergedModel: null

    clip: true

    IconPathServices {
           id: iconPathServices
    }

    LunaService {
        id: service
        name: "com.webos.surfacemanager.cardshell"
    }

    // No preference subscription of its own: the sounds and the locale used
    // below are the shell's Preferences ("preferences"), which follows them.
    // This one asked for the same keys again, once, and wrote them back there.

    Loader {
        active: !bannerItemsPopups.tablet
        sourceComponent: Component {
            Rectangle {
                color: bannerItemsPopups.color
                anchors.fill: parent
            }
        }
    }

    function isEmpty(str) {
        if (typeof str == 'undefined' || !str || str.length === 0 || str === "" || !/[^\s]/.test(str) || /^\s*$/.test(str))
        {
            return true;
        }
        else
        {
            return false;
        }
    }

    function getResourcePathFromString(entry, appId, systemResourceFolder)
    {
        var basePathRoot = "";
        if (isEmpty(entry))
            return "";

        // Absolute path?
        if (entry[0] === '/') {
            if (FileUtils.exists(entry)){
                return entry;
            }
        }

        // relative path. first check in the app folder
        service.call("luna://com.webos.service.applicationManager/getAppBasePath",
                     JSON.stringify({"appId":appId}),
                     handleGetAppInfoResponse, handleGetAppInfoError);

        function handleGetAppInfoResponse(message) {
            var response = JSON.parse(message.payload);
            if (response.returnValue && response.basePath){
                var basePath = response.basePath;
                var appFolder = basePath.match(/(.*)[\/\\]/)[1]||'';

                // Try the locale in the resources folder used by both Enyo 1 and 2.
                basePathRoot = appFolder + "/resources/" + preferences.locale + "/" + entry;
                if (FileUtils.exists(basePathRoot)){
                    return basePathRoot;
                }

                // Try in the Enyo 2 assets folder path
                basePathRoot = appFolder + "/assets/" + entry;
                if (FileUtils.exists(basePathRoot)){
                    return basePathRoot;
                }

                // Try in the standard app folder path
                basePathRoot = appFolder + "/" + entry;
                if (FileUtils.exists(basePathRoot)){
                    return basePathRoot;
                }
            }
        }

        function handleGetAppInfoError(error) {
            console.log("Could not retrieve information about current application: " + error);
        }

        // Look for it in the system folder
        basePathRoot = systemResourceFolder + "/" + entry;
        if (FileUtils.exists(basePathRoot)){
            return basePathRoot;
        }

        // ah well... we give up
        return "";
    }

    function getSoundFilePath(soundFilePath, soundFile, soundClass, appId) {
        if (isEmpty(soundFilePath) &&isEmpty(soundClass) && isEmpty(soundFile)){
            return "";
        }

        if (soundClass === "none"){
            return "";
        }

        if (soundClass === "vibrate") {
            //FIXME: We don't have vibrateNamedEffect implemented yet, so not calling it here, we're using regular vibrate for now
            //luna://com.palm.vibrate/vibrateNamedEffect '{"name":"notifications"}';
            service.call("luna://com.palm.vibrate/vibrate",
                         JSON.stringify({"period": 500, "duration": 200}),
                         undefined,
                         console.log("Unable to vibrate"));
            return "";
        }

        var streamClass = NotificationSound.streamClassFor(soundClass);

        var mySoundFilePath = "";

        if(!isEmpty(soundFilePath)){
            mySoundFilePath = soundFilePath;
        }

        if(!isEmpty(soundFile)){
            mySoundFilePath = getResourcePathFromString(soundFile, appId, Settings.lunaSystemSoundsPath);
        }

        // Only when neither soundFilePath nor soundFile gave a sound: testing
        // the soundFilePath argument here replaced a toast's own soundFile with
        // the preference tone every time.
        if (isEmpty(mySoundFilePath)) {
            if (streamClass === "ringtones") {
                mySoundFilePath = preferences.ringtoneFullPath;
            } else if (streamClass === "alerts" ||
                       streamClass === "alarm"  ||
                       streamClass === "calendar") {
                mySoundFilePath = preferences.alerttoneFullPath;
            } else {
                mySoundFilePath = preferences.notificationtoneFullPath;
            }
        }

        if (isEmpty(mySoundFilePath)) {
            if(FileUtils.exists(Settings.lunaSystemSoundsPath + "/" + Settings.lunaDefaultAlertSound)){
                mySoundFilePath = Settings.lunaSystemSoundsPath + "/" + Settings.lunaDefaultAlertSound;
            }
        }

        if (isEmpty(mySoundFilePath)) {
            return "";
        }
        if(FileUtils.exists(mySoundFilePath)){
            return mySoundFilePath;
        } else {
            return "";
        }
    }

    // On its class's stream through audiod, so audiod lowers the music under
    // an alert; the banner's own player is the fallback.
    function playNotificationSound(player, soundClass) {
        // The player resolved the path to a file:// URL; audiod wants the path.
        var path = decodeURIComponent(player.source.toString().replace(/^file:\/\//, ""));
        NotificationSound.play(path, NotificationSound.streamClassFor(soundClass),
            function(request, onReply) {
                service.call("luna://com.webos.service.audio/playSound", JSON.stringify(request),
                             function(message) { onReply(JSON.parse(message.payload)); },
                             function(error) { onReply(null); });
            },
            function() { player.play(); });
    }

    function getSoundFileDuration(duration){
        var soundFileDuration;

        if (duration <= 0) {
            soundFileDuration = -1; // use the duration of the file
        }
        // If stream class is of type notifications, then cap duration to maximum allowed by system
        if (streamClass === "notifications" && duration <= 0) {
            soundFileDuration = Settings.notificationSoundDuration;
        }
        return soundFileDuration;
    }

    property int visibleWidth: {
        var max = 0;
        for(var i=0; i<bannerItemsPopups.children.length; i++) {
            max = Math.max(max, bannerItemsPopups.children[i].width);
        }
        return max;
    }

        Repeater {
        model: bannerItemsModel
        delegate:Rectangle {
            id: itemDelegate
            objectName: "bannerItem"
            color: bannerItemsPopups.color
            width: bannerItemsPopups.tablet? 0 : bannerItemsPopups.width;
            height: Units.gu(3)
            y: bannerItemsPopups.tablet? 0 : Units.gu(3);
            anchors.right: bannerItemsPopups.tablet? parent.right : undefined;

            property int delegateIndex: index

            MediaPlayer {
                id: notifsound
                source: getSoundFilePath(object.soundFilePath, object.soundFile, object.soundClass, object.ownerId)
                //FIXME: We need to be able to set playback duration, seems duration in Audio is readonly and we'll need a Timer or NumberAnimation for this?
                //duration: getSoundFileDuration (object.duration)
                audioOutput: AudioOutput {}
            }

            Row {
                anchors.fill: parent
                anchors.margins: 0.5*Units.gu(1)
                spacing: Units.gu(0.8)

                Image {
                    id: freshItemIcon
                    height: parent.height
                    width: parent.height
                    fillMode: Image.PreserveAspectFit

                    function setSourceIcon(resolvedUrl) {
                        freshItemIcon.source = resolvedUrl;
                    }

                    Component.onCompleted: {
                        iconPathServices.setIconUrlOrDefault(object.iconPath, object.ownerId, setSourceIcon);
                    }
                }
                Text {
                    id: notifTitle
                    height: parent.height
                    width: parent.width - freshItemIcon.width
                    text: object.title.length > 0 ? object.message.length > 0 ? object.title + ": " + object.message : object.title : object.message
                    font.pixelSize: FontUtils.sizeToPixels("small")
                    font.bold: false
                    color: "white"
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignLeft
                    verticalAlignment: Text.AlignVCenter
                }
            }

            // A tap opens the app the notification is for, as legacy webOS's
            // banners did and as its entry in the list does. Without this the
            // banner let the tap through to nothing: the notification had to
            // be opened from the list. The banner goes once it has launched;
            // the toast stays listed.
            MouseArea {
                anchors.fill: parent
                enabled: bannerItemsPopups.mergedModel !== null
                onClicked: {
                    if (bannerItemsPopups.mergedModel.launchFromNotification(object)) {
                        slideItemAnimation.stop();
                        timerAnimation.stop();
                        bannerItemsModel.remove(itemDelegate.delegateIndex);
                    }
                }
            }

            SequentialAnimation {
                id: slideItemAnimation
                running: false

                NumberAnimation {
                    target: itemDelegate
                    property: bannerItemsPopups.tablet? "width" : "y";
                    to: bannerItemsPopups.tablet? bannerItemsPopups.width : 0;
                    duration: 500;
                    easing.type: Easing.InOutQuad
                }

                ScriptAction {
                    script: {
                        if(!isEmpty(notifsound.source))
                        {
                            playNotificationSound(notifsound, object.soundClass);
                        }

                    }
                }
                // Legacy webOS showed a lone banner for 5 seconds and only
                // dropped to 2 seconds per banner when more were queued
                // behind it (BannerMessageHandler's kMaxShowTimeMs /
                // kMinShowTimeMs); evaluated when the slide-in starts.
                PauseAnimation { duration: bannerItemsPopups.tablet? 0 : (bannerItemsModel.count > 1 ? 2000 : 5000); }

                ScriptAction {
                    script: if (bannerItemsPopups.tablet)
                                timerAnimation.start();
                            else
                                bannerItemsModel.remove(delegateIndex);
                }
            }

            Timer {
                id: timerAnimation
                running: false
                interval: bannerItemsModel.count > 1 ? 2000 : 5000
                onTriggered: {
                    slideOutItemAnimation.start();
                }
            }

            SequentialAnimation {
                id: slideOutItemAnimation
                running: false

                NumberAnimation {
                    target: itemDelegate
                    property: "width"; to: 0; duration: 500; easing.type: Easing.InOutQuad
                }

                ScriptAction {
                    script: bannerItemsModel.remove(delegateIndex);
                }
            }

            onDelegateIndexChanged: {
                if( (delegateIndex === 0) && !bannerItemsPopups.tablet )
                    slideItemAnimation.start();
            }

            Connections {
                target: bannerItemsPopups.tablet? bannerItemsPopups.popupModel : null;
                function onCountChanged() {
                    if (delegateIndex < bannerItemsPopups.popupModel.count-1) {
                        itemDelegate.opacity = 0.5;
                        if (timerAnimation.running) {
                            timerAnimation.stop();
                            timerAnimation.triggered();
                        }
                        else {
                            timerAnimation.interval = 0;
                        }
                    }
                }
            }

            Component.onCompleted: {
                if( delegateIndex === 0 )
                    slideItemAnimation.start();
                else if (bannerItemsPopups.tablet)
                    slideItemAnimation.start();
            }
        }
    }
}

