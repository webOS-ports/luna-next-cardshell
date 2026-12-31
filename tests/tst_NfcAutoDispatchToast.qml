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
import WebOSCompositorBase 1.0

import "../qml/NFC"
import "../qml/Notifications"

/*
 * A tag with a link, a number, an address or a place is acted on at once, and
 * the shell says so with a toast: "Opening https://...". That is status text,
 * so it is a "light" toast, which is its banner and nothing more. A toast sent
 * with no type is made "standard" by notificationmgr, as by luneos-components'
 * stand-in for it here, and the shell lists those in the notifications until
 * they are swiped away: one more for every tag read.
 */
Item {
    id: page
    width: 480
    height: 800

    Component {
        id: dispatchComponent
        NfcAutoDispatch {}
    }

    Component {
        id: mergedModelComponent
        NotificationsMergedModel {}
    }

    TestCase {
        name: "NfcAutoDispatchToast"
        when: windowShown

        property Item dispatch: null
        property var merged: null

        function init() {
            ModelSingletons.toastModel.clear();
            dispatch = createTemporaryObject(dispatchComponent, page);
            verify(dispatch !== null);
            merged = createTemporaryObject(mergedModelComponent, page);
            verify(merged !== null);
        }

        function tap(uri) {
            dispatch.onTagInfoChanged({"payload": JSON.stringify({
                "returnValue": true, "present": true,
                "tag": {"records": [{"kind": "uri", "uri": uri}]}})});
        }

        function test_statusTextIsNotListed_data() {
            return [
                {"tag": "link", "uri": "https://www.webos-ports.org/", "message": "Opening https://www.webos-ports.org/"},
                {"tag": "number", "uri": "tel:+31201234567", "message": "Calling +31201234567"},
                {"tag": "address", "uri": "mailto:someone@example.org", "message": "Composing email to someone@example.org"},
                {"tag": "place", "uri": "geo:52.37,4.89", "message": "Opening location"}
            ];
        }

        function test_statusTextIsNotListed(data) {
            tap(data.uri);

            var toasts = ModelSingletons.toastModel;
            compare(toasts.count, 1);
            var toast = toasts.get(0);
            compare(toast.message, data.message);
            compare(toast.sourceId, "com.webos.surfacemanager.cardshell");
            compare(toast.type, "light");
            verify(!merged.isSticky(toast), "the toast would stay in the notifications");
        }

        // What the service makes of a toast with no type: that one is listed.
        function test_standardToastIsListed() {
            verify(merged.isSticky({"type": "standard"}));
        }

        function test_unknownSchemeSaysNothing() {
            tap("bitcoin:1BoatSLRHtKNngkdXEeobR76b53LETtpyT");
            compare(ModelSingletons.toastModel.count, 0);
        }
    }
}
