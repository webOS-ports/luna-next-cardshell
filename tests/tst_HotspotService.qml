import QtQuick 2.0
import QtTest 1.0

import "../qml/Connectors"
import "../qml/StatusBar/SystemMenu"

/*
 * HotspotService: the status bar icon and both system menus show the hotspot
 * from this, so "on" must be what connman reports and not what was asked for,
 * and a tap must not ask connman for a hotspot it can only refuse.
 */
TestCase {
    name: "HotspotService"

    // connman's wifi technology, as far as the service uses it. Like connman,
    // it does not change "tethering" by itself: a test says what it answered.
    QtObject {
        id: wifi
        property bool available: true
        property bool powered: true
        property bool accepts: true
        property bool tethering: false
        property string tetheringId: "LuneOS"
        property string tetheringPassphrase: "12345678"
        property var asked: []
        onTetheringChanged: asked.push(tethering)
    }

    HotspotService {
        id: service
        technology: wifi
    }

    SignalSpy {
        id: setup
        target: service
        signalName: "setupNeeded"
    }

    HotspotElement {
        id: element
        on: service.on
    }

    function init() {
        wifi.available = true;
        wifi.powered = true;
        wifi.tethering = false;
        wifi.tetheringId = "LuneOS";
        wifi.tetheringPassphrase = "12345678";
        wifi.asked = [];
        service.switching = false;
        setup.clear();
    }

    function test_follows_connman() {
        compare(service.available, true);
        compare(service.on, false);

        // switched in Settings, or brought back by connman after a restart
        wifi.tethering = true;
        compare(service.on, true);
        wifi.tethering = false;
        compare(service.on, false);
    }

    function test_needs_wifi_on() {
        wifi.tethering = true;
        wifi.powered = false;
        compare(service.available, false);
        compare(service.on, false);

        wifi.asked = [];
        service.toggle();
        compare(wifi.asked.length, 0);
        compare(service.switching, false);

        wifi.powered = true;
        wifi.available = false;
        compare(service.available, false);
        compare(service.on, false);
    }

    function test_toggle_on_and_off() {
        service.toggle();
        compare(wifi.asked, [true]);
        compare(service.on, true);
        compare(service.switching, false);

        service.toggle();
        compare(wifi.asked, [true, false]);
        compare(service.on, false);
    }

    function test_no_name_or_password_goes_to_settings_data() {
        return [
            { tag: "no name", id: "", passphrase: "12345678" },
            { tag: "no password", id: "LuneOS", passphrase: "" },
            { tag: "password too short for WPA", id: "LuneOS", passphrase: "1234567" }
        ];
    }

    function test_no_name_or_password_goes_to_settings(data) {
        wifi.tetheringId = data.id;
        wifi.tetheringPassphrase = data.passphrase;
        compare(service.configured, false);

        service.toggle();
        compare(setup.count, 1);
        compare(wifi.asked.length, 0);
        compare(service.switching, false);
    }

    function test_off_needs_no_name_or_password() {
        wifi.tethering = true;
        wifi.asked = [];
        wifi.tetheringPassphrase = "";

        service.toggle();
        compare(setup.count, 0);
        compare(wifi.asked, [false]);
        compare(service.on, false);
    }

    function test_switching_ends_when_wifi_goes() {
        service.switching = true;
        wifi.powered = false;
        compare(service.switching, false);
    }

    function test_menu_text() {
        compare(findText(element), "Turn on Hotspot");
        wifi.tethering = true;
        compare(findText(element), "Turn off Hotspot");
    }

    function findText(item) {
        for (var i = 0; i < item.children.length; i++) {
            var child = item.children[i];
            if (child.hasOwnProperty("text") && child.hasOwnProperty("font") && child.text !== "")
                return child.text;
            var found = findText(child);
            if (found)
                return found;
        }
        return "";
    }
}
