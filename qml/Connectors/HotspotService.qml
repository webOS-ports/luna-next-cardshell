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
import Connman 0.2

/*!
 * \brief The Wi-Fi hotspot: whether it is on, and switching it.
 *
 * connman's own state of the wifi technology, so the status bar icon and the
 * system menu follow a hotspot that Settings switched, or that connman
 * brought back after a restart, as well as one switched from here.
 */
Item {
    id: hotspotService

    //! Wi-Fi is there and on: connman refuses a hotspot without it.
    readonly property bool available: technology.available && technology.powered
    readonly property bool on: available && technology.tethering
    //! A name and a password have been set (in Settings, Hotspot).
    readonly property bool configured: technology.tetheringId !== "" &&
                                       technology.tetheringPassphrase.length >= 8
    //! Asked for and not there yet. The hotspot takes a second or two.
    property bool switching: false

    //! Asked to turn on a hotspot that has no name or password yet.
    signal setupNeeded()

    //! connman's wifi technology; a test puts its own in.
    property QtObject technology: NetworkTechnology {
        path: "/net/connman/technology/wifi"
    }

    function toggle() {
        if (!available)
            return;

        if (!on && !configured) {
            setupNeeded();
            return;
        }

        // No guess at the outcome: on follows what connman reports, so
        // nothing claims a hotspot that connman refused.
        switching = true;
        switchingTimeout.restart();
        technology.tethering = !technology.tethering;
    }

    onOnChanged: {
        switching = false;
        switchingTimeout.stop();
    }
    onAvailableChanged: {
        if (!available) {
            switching = false;
            switchingTimeout.stop();
        }
    }

    // connman said no (or nothing): stop showing it as under way.
    Timer {
        id: switchingTimeout
        interval: 10000
        onTriggered: hotspotService.switching = false
    }
}
