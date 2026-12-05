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

import QtQuick 2.12
import LuneOS.Service 1.0

/*
 * The angle the application in front holds the screen at: 0 for a PDK
 * title (appinfo.json "type": "pdk"), -1 for any other, which leaves the
 * turn to the phone.
 *
 * A PDK title draws its whole frame, already turned the way it plays, and
 * reads the accelerometer itself for tilt. webOS never turned one: in 2.2.4
 * LunaSysMgr gave a turn of the phone only to web apps
 * (WebAppManager::onSetOrientation, and a card web app only when it allowed
 * it), and a PDK title's CardHostWindow had no orientation at all. Turned
 * here as well, a title held sideways came out a quarter turn off and
 * shrunk into a landscape card.
 */
Item {
    id: appOrientationLock

    //! The application window in front, or null when the shell's own UI is.
    property Item window: null

    readonly property string appId: window && window.appId ? String(window.appId) : ""

    readonly property int angle: __types[appId] === "pdk" ? 0 : -1

    //! Asks for an application's type; calls done(type), with "" when it has
    //! none, or done(null) when it could not be found out. The tests replace it.
    property var lookUp: function (id, done) {
        appInfoService.call("luna://com.webos.service.applicationManager/getAppInfo",
            JSON.stringify({ "id": id }),
            function (message) {
                var response = JSON.parse(message.payload);
                if (!response.returnValue || !response.appInfo) {
                    done(null);
                    return;
                }
                done(response.appInfo.type ? String(response.appInfo.type) : "");
            },
            function (message) {
                console.warn("AppOrientationLock: no app info for " + id + ": " + message);
                done(null);
            });
    }

    // appId -> type, for each application asked about. One that could not be
    // found out is not kept, so it is asked again the next time it is in front.
    property var __types: ({})
    property var __asking: ({})

    onAppIdChanged: __ask(appId)
    Component.onCompleted: __ask(appId)

    function __ask(id) {
        if (id === "" || __types.hasOwnProperty(id) || __asking[id])
            return;
        __asking[id] = true;
        lookUp(id, function (type) {
            delete __asking[id];
            if (type === null)
                return;
            var types = Object.assign({}, __types);
            types[id] = type;
            __types = types;
        });
    }

    LunaService {
        id: appInfoService
        name: "com.webos.surfacemanager.cardshell"
    }
}
