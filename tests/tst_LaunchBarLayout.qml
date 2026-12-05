import QtQuick 2.0
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * The launch bar stores the user's arrangement in db8 and falls back to
 * default-dock-positions.json only when nothing is stored. An emptied bar was
 * stored as no rows at all, so the next start found "nothing stored" and the
 * default icons came back. It is now stored as a marker row with no appId and
 * read back as an empty arrangement.
 */
Item {
    width: 600; height: 800

    ListModel {
        id: apps
        signal appsModelRefreshed
        // An "id" role can't be a ListElement property; the real apps model
        // appends its entries too.
        Component.onCompleted: {
            ["org.webosports.tests.dummyWindow",
             "org.webosports.tests.fakeDashboardWindow",
             "org.webosports.tests.fakePopupAlertWindow",
             "org.webosports.tests.dummyWindow2"].forEach(function(appId) {
                append({ id: appId, icon: "" });
            });
        }
    }

    LaunchBar {
        id: bar
        width: 600; height: 80
        appsModel: apps
    }

    function dbResult(rows) {
        return { payload: JSON.stringify({ returnValue: true, results: rows }) };
    }

    TestCase {
        name: "LaunchBarLayout"
        when: windowShown

        function init() {
            // The defaults come from a file:// XHR; wait until they are shown.
            tryVerify(function() { return bar.currentLayout().length > 0; }, 2000,
                      "default icons never appeared");
        }

        function cleanup() {
            // Back to "nothing stored", so every test starts from the defaults.
            bar._savedLayout = null;
            bar.refreshConfig();
        }

        function test_an_emptied_bar_is_stored_as_something() {
            var rows = bar.layoutRows([]);
            compare(rows.length, 1, "an empty bar must still leave a row behind");
            compare(rows[0].appId, "");
        }

        function test_the_marker_reads_back_as_an_empty_arrangement() {
            var layout = bar.layoutFromRows(bar.layoutRows([]));
            verify(layout !== null, "an emptied bar read back as 'nothing stored'");
            compare(layout.length, 0);
        }

        function test_nothing_stored_still_means_defaults() {
            compare(bar.layoutFromRows([]), null);
            compare(bar.layoutFromRows(undefined), null);
        }

        function test_an_arrangement_round_trips_in_order() {
            var ids = ["org.webosports.tests.dummyWindow2", "org.webosports.tests.dummyWindow"];
            // db8 may hand the rows back in any order; pos decides.
            var rows = bar.layoutRows(ids).reverse();
            compare(bar.layoutFromRows(rows), ids);
        }

        function test_an_emptied_bar_stays_empty_after_a_restart_and_a_refresh() {
            bar.__quickLaunchBarDBResult(dbResult(bar.layoutRows([])));
            compare(bar.currentLayout().length, 0, "the defaults came back on start");

            apps.appsModelRefreshed();
            compare(bar.currentLayout().length, 0, "the defaults came back on refresh");
        }
    }
}
