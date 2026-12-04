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
import LuneOS.Service 1.0
import LuneOS.System 1.0

/*
 * Offers a restart when a SIM card is taken out, on a device that cannot see
 * one put in while it runs.
 *
 * Some modems notice a card going (it stops answering) but never look for a
 * new one until they start again: the Galaxy A3 (2015) is one, measured on
 * Halium and on mainline. Nothing above the modem can fix that, so the user
 * is told when it matters. luneos-device-config writes the device's answer
 * from deviceinfo_sim_hotplug to /etc/luneos/sim-hotplug.json; only
 * {"hotplug": false} turns this on. Without it nothing is subscribed to.
 *
 * A removal is a slot whose "present" goes from true to false on
 * com.palm.telephony/simListQuery while "powered" (modem powered and online)
 * is true before and after. Airplane mode leaves the card present, and a
 * modem or oFono going away takes "powered" with it, so neither asks. The
 * first reply, and the first after telephonyd comes back, is only taken in.
 * One question per removal: the slot has to hold a card again first.
 */
Item {
    id: area

    readonly property string busName: "com.webos.surfacemanager.cardshell"
    readonly property string simList: "luna://com.palm.telephony/simListQuery"
    readonly property string reboot: "luna://com.webos.service.sleep/shutdown/machineReboot"

    //! Written by luneos-device-config, the shipped {} otherwise.
    property string configPath: "/etc/luneos/sim-hotplug.json"
    //! The bus: a LunaService; a stand-in in the tests.
    property QtObject bus: lunaService
    //! Whether telephonyd is on the bus: a ServiceStatus; a stand-in in the tests.
    property QtObject telephony: telephonyStatus

    //! False only on a device that says it cannot see a card put in.
    readonly property bool hotplug: _readHotplug(configPath)
    readonly property bool asking: prompt.asking

    property var _subscription: null
    property var _previous: null

    // Dialog dims all of it, and takes the presses on it, while asking.
    anchors.fill: parent

    function _readHotplug(path) {
        var xhr = new XMLHttpRequest();
        try {
            xhr.open("GET", "file://" + path, false);
            xhr.send(null);
            var config = JSON.parse(xhr.responseText);
            return !(config && config.hotplug === false);
        } catch (e) {
            return true;
        }
    }

    function start() {
        if (hotplug || _subscription !== null || !telephony || !telephony.available)
            return;
        _previous = null;
        _subscription = bus.subscribe(simList, JSON.stringify({"subscribe": true}),
                                      _onSims, _onError) || null;
    }

    function stop() {
        if (_subscription && typeof _subscription.cancel === "function")
            _subscription.cancel();
        _subscription = null;
    }

    function _onSims(message) {
        var reply;
        try {
            reply = JSON.parse(message.payload) || {};
        } catch (e) {
            return;
        }
        // An error reply carries no sims.
        if (!Array.isArray(reply.sims))
            return;

        var now = {};
        var removed = [];
        for (var i = 0; i < reply.sims.length; i++) {
            var s = reply.sims[i];
            if (!s || s.simId === undefined)
                continue;
            var id = String(s.simId);
            var was = _previous ? _previous[id] : undefined;
            var entry = {"present": s.present === true, "powered": s.powered === true};
            if (was && was.present && was.powered && !entry.present && entry.powered)
                removed.push(s);
            now[id] = entry;
        }
        var dual = reply.sims.length > 1;
        _previous = now;

        if (removed.length > 0 && !prompt.asking) {
            var s0 = removed[0];
            prompt.ask(dual ? String(s0.name || ("SIM " + (Number(s0.simId) + 1))) : "");
        }
    }

    function _onError(message) {
        console.warn("SimRestartPromptArea: simListQuery: " + (message ? message.payload : ""));
        stop();
    }

    function answer(restart) {
        if (!restart)
            return;
        bus.call(reboot, JSON.stringify({"reason": "SIM card changed"}),
                 function () {},
                 function (message) {
                     console.warn("SimRestartPromptArea: machineReboot: " + (message ? message.payload : ""));
                 });
    }

    LunaService {
        id: lunaService
        name: area.busName
        onInitialized: area.start()
    }

    ServiceStatus {
        id: telephonyStatus
        serviceName: "com.palm.telephony"
        clientName: area.busName
    }

    Connections {
        target: area.telephony
        ignoreUnknownSignals: true
        function onAvailableChanged() {
            if (area.telephony.available) {
                area.start();
            } else {
                // A telephonyd that went knows nothing of what it said before.
                area.stop();
                prompt.withdraw();
            }
        }
    }

    Component.onCompleted: start()

    SimRestartPrompt {
        id: prompt
        objectName: "simRestartPrompt"
        onAnswered: (restart) => area.answer(restart)
    }
}
