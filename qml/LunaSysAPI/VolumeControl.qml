/*
 * Copyright (C) 2014 Simon Busch <morphis@gravedo.de>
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
import LuneOS.Service 1.0
import LuneOS.System 1.0
import LunaNext.Common 0.1
import LunaNext.Shell 0.1

import "VolumeKeyRequest.js" as VolumeKeyRequest

Item {
    id: volumeControl

    //! A volume key going down and coming up, auto-repeats left out. Only from
    //! a luneos-components whose VolumeKeys says so (keyPressed/keyReleased);
    //! an older one never emits these.
    signal volumeKeyPressed(int key)
    signal volumeKeyReleased(int key)

    //! The volume keys go to the application in front instead of changing the
    //! volume (a camera's shutter); never during a call, whose volume they are.
    property bool passToWindow: false

    VolumeKeys {
        id: volumeKeys
        onVolumeUp: handleVolumeUp()
        onVolumeDown: handleVolumeDown()
    }

    // A Binding, not passToWindow: in VolumeKeys, so that a VolumeKeys without
    // the property (an older luneos-components) only warns.
    Binding {
        target: volumeKeys
        property: "passToWindow"
        value: volumeControl.passToWindow && !volumeControl.inCall
    }

    // Not onKeyPressed in VolumeKeys itself: with a VolumeKeys that lacks the
    // signal, that would stop this whole file from loading.
    Connections {
        target: volumeKeys
        ignoreUnknownSignals: true
        function onKeyPressed(key) { volumeControl.volumeKeyPressed(key); }
        function onKeyReleased(key) { volumeControl.volumeKeyReleased(key); }
    }

    // Volume state, tracked from audiod so the keys can step it themselves.
    //
    // These used to call org.webosports.service.audio, the audio-service LuneOS
    // no longer ships. audiod claims the bus name, so the calls arrived but found
    // no such method and the keys did nothing at all.
    //
    // audiod's own master/volumeUp moves the volume by exactly 1
    // (volume = displayVol+1 in OSEMasterVolumeManager), while the on-screen
    // indicator quantises to tens - Math.round(volume/11)*10 picks one of eleven
    // notification-music-indicator-N images. One press would move the bar by a
    // tenth of a step, so set the volume directly in steps of 10 instead, which
    // is what the old service did.
    property string soundOutput: "pcm_output"
    //! The last status that named an output, and audiod's input devices:
    //! the keys never move an input (see VolumeKeyRequest.js).
    property string _lastOutput: "pcm_output"
    property var _inputDevices: []
    property int currentVolume: 50
    readonly property int volumeStep: VolumeKeyRequest.step

    //! A call is up: the keys move its volume (see VolumeKeyRequest.js).
    property bool inCall: false

    Component.onCompleted: {
        audioService.subscribe("luna://com.webos.service.audio/master/getVolume",
                               JSON.stringify({"subscribe": true}),
                               handleVolumeStatus, handleVolumeError);
        audioService.subscribe("luna://com.webos.service.audio/listSupportedDevices",
                               JSON.stringify({"subscribe": true}),
                               handleDeviceList, handleVolumeError);
    }

    function handleDeviceList(message) {
        volumeControl._inputDevices = VolumeKeyRequest.inputDevicesOf(JSON.parse(message.payload));
        volumeControl.soundOutput = VolumeKeyRequest.keyOutputWithInputs(volumeControl.soundOutput,
                                                                          volumeControl._lastOutput,
                                                                          volumeControl._inputDevices);
    }

    // Subscribed again whenever audiod comes back, so a restarted audiod
    // does not leave the keys on the master volume during a call.
    ServiceStatus {
        id: phoneStatusService
        serviceName: "com.palm.audio"
        clientName: "com.webos.surfacemanager.cardshell"

        onAvailableChanged: {
            if (available) {
                audioService.subscribe("luna://com.palm.audio/phone/status",
                                       JSON.stringify({"subscribe": true}),
                                       volumeControl.handlePhoneStatus,
                                       volumeControl.handlePhoneError);
            } else {
                volumeControl.inCall = false;
            }
        }
    }

    function handlePhoneStatus(message) {
        volumeControl.inCall = VolumeKeyRequest.inCallOf(JSON.parse(message.payload));
    }

    function handlePhoneError(message) {
        console.log("VolumeControl: cannot follow the call: " + message.payload);
        volumeControl.inCall = false;
    }

    function handleVolumeStatus(message) {
        var payload = JSON.parse(message.payload);
        // audiod nests these under volumeStatus; accept a flat payload too.
        var status = payload.hasOwnProperty("volumeStatus") ? payload.volumeStatus : payload;
        var named = typeof status.soundOutput === "string" && status.soundOutput.length > 0;
        var output = VolumeKeyRequest.keyOutputAfterStatus(volumeControl.soundOutput,
                                                           status.soundOutput,
                                                           volumeControl._inputDevices);
        // An input's status says nothing about the volume the keys move.
        if (named && output !== status.soundOutput)
            return;
        if (status.hasOwnProperty("volume"))
            volumeControl.currentVolume = status.volume;
        if (named) {
            volumeControl.soundOutput = output;
            volumeControl._lastOutput = output;
        }
    }

    function handleVolumeError(message) {
        console.log("VolumeControl: cannot track the volume: " + message.payload);
    }

    function handleKey(up) {
        var request = VolumeKeyRequest.forKey(up, volumeControl.inCall,
                                              volumeControl.soundOutput,
                                              volumeControl.currentVolume);
        if (request.volume >= 0)
            volumeControl.currentVolume = request.volume;
        audioService.call(request.uri, JSON.stringify(request.payload), null, null);
    }

    function handleVolumeUp() {
        handleKey(true);
    }

    // When set, every step the volume-down key makes (the press and each
    // auto-repeat) goes to this function instead, which steps the volume
    // through stepVolumeDown() if it decides to. ScreenshotChord uses it so
    // that volume down pressed as part of volume down + power does not step
    // the volume at all.
    property var volumeDownHandler: null

    function handleVolumeDown() {
        if (volumeControl.volumeDownHandler)
            volumeControl.volumeDownHandler();
        else
            stepVolumeDown();
    }

    function stepVolumeDown() {
        handleKey(false);
    }

    function setMute(mute) {
        audioService.call("luna://com.webos.service.audio/master/muteVolume",
                          JSON.stringify({"soundOutput": volumeControl.soundOutput,
                                          "mute": mute}), null, null);
    }

    LunaService {
        id: audioService
        name: "com.webos.surfacemanager.cardshell"
    }
}
