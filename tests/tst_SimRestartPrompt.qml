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
import QtTest 1.0

import "../qml/Notifications"

/*
 * A device that cannot see a SIM put in while it runs offers a restart when
 * one is taken out, once per removal, and only then: not in airplane mode, not
 * when oFono or the modem goes, not on a device that says nothing or says it
 * can. The bus is a stand-in that records subscriptions and calls; telephony
 * stands in for the ServiceStatus of com.palm.telephony.
 */
Item {
    id: page
    width: 480
    height: 800

    function dataPath(name) {
        return Qt.resolvedUrl("data/" + name).toString().replace(/^file:\/\//, "");
    }

    Component {
        id: busComponent
        QtObject {
            property var subscriptions: []
            property var calls: []
            function subscribe(uri, args, ok, err) {
                var s = {"uri": uri, "args": JSON.parse(args), "ok": ok, "err": err, "cancelled": false};
                s.cancel = function () { s.cancelled = true; };
                subscriptions = subscriptions.concat([s]);
                return s;
            }
            function call(uri, args, ok, err) {
                calls = calls.concat([{"uri": uri, "args": JSON.parse(args), "ok": ok, "err": err}]);
                return {"cancel": function () {}};
            }
            function open() {
                return subscriptions.filter(function (s) { return !s.cancelled; });
            }
            function send(reply) {
                var subs = open();
                subs[subs.length - 1].ok({"payload": JSON.stringify(reply)});
            }
        }
    }

    Component {
        id: telephonyComponent
        QtObject {
            property bool available: true
        }
    }

    Component {
        id: areaComponent
        SimRestartPromptArea {}
    }

    TestCase {
        name: "SimRestartPrompt"
        when: windowShown

        property QtObject bus: null
        property QtObject telephony: null
        property Item area: null

        function make(config) {
            bus = createTemporaryObject(busComponent, page);
            telephony = createTemporaryObject(telephonyComponent, page);
            area = createTemporaryObject(areaComponent, page,
                                         {"configPath": page.dataPath(config), "bus": bus,
                                          "telephony": telephony});
            verify(area !== null);
            return area;
        }

        function sim(id, present, powered, name) {
            return {"simId": id, "present": present, "powered": powered, "name": name || ""};
        }

        function sims(list) {
            bus.send({"returnValue": true, "simCount": list.length, "sims": list});
        }

        function child(name) {
            var c = findChild(area, name);
            verify(c !== null, name);
            return c;
        }

        function reboots() {
            return bus.calls.filter(function (c) { return c.uri.endsWith("/shutdown/machineReboot"); });
        }

        function removeOne() {
            sims([sim(0, true, true)]);
            sims([sim(0, false, true)]);
        }

        // ---- which devices ask

        function test_unknown_device_does_nothing() {
            make("sim-hotplug-default.json");
            verify(area.hotplug);
            compare(bus.subscriptions.length, 0);
        }

        function test_no_config_file_does_nothing() {
            make("does-not-exist.json");
            verify(area.hotplug);
            compare(bus.subscriptions.length, 0);
        }

        function test_device_that_can_does_nothing() {
            make("sim-hotplug-true.json");
            verify(area.hotplug);
            compare(bus.subscriptions.length, 0);
        }

        function test_device_that_cannot_subscribes() {
            make("sim-hotplug-false.json");
            verify(!area.hotplug);
            compare(bus.open().length, 1);
            verify(bus.open()[0].uri.endsWith("com.palm.telephony/simListQuery"));
            compare(bus.open()[0].args.subscribe, true);
        }

        // ---- what counts as a removal

        function test_removal_asks() {
            make("sim-hotplug-false.json");
            removeOne();
            verify(area.asking);
            verify(child("simRestartPrompt").message.indexOf("Restart it") >= 0);
            // One slot: the message names none.
            compare(child("simRestartPrompt").message.indexOf(" was taken out"), -1);
        }

        function test_no_card_at_start_does_not_ask() {
            make("sim-hotplug-false.json");
            sims([sim(0, false, true)]);
            sims([sim(0, false, true)]);
            verify(!area.asking);
        }

        function test_airplane_mode_does_not_ask() {
            make("sim-hotplug-false.json");
            sims([sim(0, true, true)]);
            sims([sim(0, true, false)]);
            sims([sim(0, true, true)]);
            verify(!area.asking);
        }

        function test_card_out_in_airplane_mode_does_not_ask() {
            make("sim-hotplug-false.json");
            sims([sim(0, true, false)]);
            sims([sim(0, false, false)]);
            verify(!area.asking);
        }

        function test_modem_going_does_not_ask() {
            make("sim-hotplug-false.json");
            sims([sim(0, true, true)]);
            sims([sim(0, false, false)]);
            verify(!area.asking);
        }

        // A modem coming back up (rild restart) may report the card absent
        // for a moment while it is still off.
        function test_modem_restart_does_not_ask() {
            make("sim-hotplug-false.json");
            sims([sim(0, true, true)]);
            sims([sim(0, true, false)]);
            sims([sim(0, false, true)]);
            verify(!area.asking);
        }

        function test_error_reply_is_ignored() {
            make("sim-hotplug-false.json");
            sims([sim(0, true, true)]);
            bus.send({"returnValue": false, "errorText": "busy"});
            sims([sim(0, false, true)]);
            verify(area.asking);
        }

        function test_dual_sim_names_the_slot() {
            make("sim-hotplug-false.json");
            sims([sim(0, true, true, "Odido"), sim(1, true, true, "Vodafone")]);
            sims([sim(0, true, true, "Odido"), sim(1, false, true, "Vodafone")]);
            verify(area.asking);
            verify(child("simRestartPrompt").message.indexOf("Vodafone was taken out") === 0);
        }

        // ---- once per removal

        function test_later_is_not_asked_again() {
            make("sim-hotplug-false.json");
            removeOne();
            mouseClick(child("simRestartLater"));
            verify(!area.asking);
            sims([sim(0, false, true)]);
            sims([sim(0, false, true)]);
            verify(!area.asking);
            compare(reboots().length, 0);
        }

        function test_asked_again_after_a_card_came_back() {
            make("sim-hotplug-false.json");
            removeOne();
            mouseClick(child("simRestartLater"));
            removeOne();
            verify(area.asking);
        }

        // ---- the answer

        function test_restart_reboots() {
            make("sim-hotplug-false.json");
            removeOne();
            tryVerify(function () { return child("simRestartNow").enabled; }, 3000);
            mouseClick(child("simRestartNow"));
            compare(reboots().length, 1);
            compare(reboots()[0].args.reason, "SIM card changed");
            verify(!area.asking);
        }

        function test_restart_needs_the_arm_delay() {
            make("sim-hotplug-false.json");
            removeOne();
            verify(!child("simRestartNow").enabled);
            child("simRestartPrompt")._answer(true);
            compare(reboots().length, 0);
            verify(area.asking);
        }

        // ---- telephonyd coming and going

        function test_telephonyd_restart_starts_over() {
            make("sim-hotplug-false.json");
            sims([sim(0, true, true)]);
            telephony.available = false;
            compare(bus.open().length, 0);
            telephony.available = true;
            compare(bus.open().length, 1);
            // The first reply of the new subscription is only taken in.
            sims([sim(0, false, true)]);
            verify(!area.asking);
        }

        function test_telephonyd_going_withdraws_the_question() {
            make("sim-hotplug-false.json");
            removeOne();
            telephony.available = false;
            verify(!area.asking);
        }

        function test_waits_for_telephonyd() {
            bus = createTemporaryObject(busComponent, page);
            telephony = createTemporaryObject(telephonyComponent, page, {"available": false});
            area = createTemporaryObject(areaComponent, page,
                                         {"configPath": page.dataPath("sim-hotplug-false.json"),
                                          "bus": bus, "telephony": telephony});
            compare(bus.subscriptions.length, 0);
            telephony.available = true;
            compare(bus.open().length, 1);
        }
    }
}
