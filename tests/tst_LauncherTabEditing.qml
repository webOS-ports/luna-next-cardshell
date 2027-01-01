import QtQuick 2.15
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * webOS CE's tab editing (LunaCE pagetabbar.cpp, dimensionslauncher.cpp,
 * renamedialog.cpp): a tab held for 700 ms opens Rename Tab, a hold of 650 ms
 * on the empty part of the tab row shows a "+" that asks for a New Tab, at
 * most six tabs besides Android, and a tab the user added can be deleted from
 * its Rename dialog, its apps going to the end of the first tab. A tab is
 * known by its id, so renaming one leaves its apps where they are.
 */
Item {
    id: root
    width: 800; height: 600

    ListModel {
        id: apps
        signal appsModelRefreshed()
        // "id" cannot be a ListElement role
        Component.onCompleted: {
            append({ id: "com.palm.app.email", title: "Email", icon: "", category: "" });
            append({ id: "com.palm.app.calendar", title: "Calendar", icon: "", category: "" });
        }
    }

    FullLauncher {
        id: launcher
        width: 800; height: 600
        commonAppsModel: apps
    }

    TestCase {
        name: "LauncherTabEditing"
        when: windowShown

        property var config: launcher.launcherTabConfig
        property var row: null
        property var dialog: null

        function find(item, name) {
            if (item.objectName === name)
                return item;
            var kids = item.children || [];
            for (var i = 0; i < kids.length; ++i) {
                var found = find(kids[i], name);
                if (found)
                    return found;
            }
            return null;
        }
        function tab(id) { return find(launcher, "launcherTab_" + id); }
        function tabIds() {
            var out = [];
            for (var i = 0; i < row.model.count; ++i)
                out.push(row.model.get(i).text);
            return out;
        }
        function field() { return find(dialog, "tabNameField"); }
        // the tab row scrolls a tab into view; wait for it to stop
        function rowAtRest() {
            tryVerify(function() { return !row.moving && !row.flicking; }, 1000);
            wait(300);
        }
        function hold(item, ms) {
            mousePress(item, item.width / 2, item.height / 2);
            wait(ms);
            mouseRelease(item, item.width / 2, item.height / 2);
        }
        function type(text) {
            field().selectAll();
            for (var i = 0; i < text.length; ++i)
                keyClick(text[i]);
        }
        function addTab(name) {
            // on a row that scrolls, the empty part is at its end
            row.positionViewAtEnd();
            rowAtRest();
            var area = find(launcher, "addTabArea");
            hold(area, 750);
            var plus = find(launcher, "addTabButton");
            verify(plus.visible, "the + after the hold");
            var at = plus.mapToItem(area, plus.width / 2, plus.height / 2);
            mouseClick(area, at.x, at.y);
            tryVerify(function() { return dialog.visible; }, 1000);
            type(name);
            keyClick(Qt.Key_Return);
            rowAtRest();
        }

        function initTestCase() {
            launcher.state = "visible";
            tryVerify(function() { return launcher.mapToItem(root, 0, 0).y === 0 && launcher.visible; }, 2000);
            row = tab("Apps").ListView.view;
            dialog = find(launcher, "tabNameDialog");
            verify(row && dialog);
        }

        function cleanup() {
            if (dialog.visible)
                dialog.finish(false, false);
            var users = config.userTabs.map(function(t) { return t.tabId; });
            for (var i = 0; i < users.length; ++i)
                launcher.deleteTab(users[i]);
            config.labels = {};
            row.currentIndex = 0;
            wait(50);
        }

        function test_a_tap_on_a_tab_only_goes_there() {
            mouseClick(tab("Downloads"));
            compare(row.currentIndex, tabIds().indexOf("Downloads"));
            verify(!dialog.visible);
        }

        function test_holding_a_tab_renames_it_and_keeps_its_id() {
            hold(tab("Apps"), 800);
            verify(dialog.visible, "Rename Tab after 700 ms");
            compare(dialog.prompt, "Rename Tab");
            compare(field().text, "Apps");
            verify(!find(dialog, "tabDeleteButton").visible, "a built-in tab cannot be deleted");
            compare(row.currentIndex, 0, "the hold's release is not a tap");
            type("Games");
            keyClick(Qt.Key_Return);
            verify(!dialog.visible);
            compare(config.labelOf("Apps"), "Games");
            compare(tabIds()[0], "Apps", "still the Apps tab underneath");
            compare(tab("Apps").title, "Games");
        }

        // the system keyboard does not come up for the shell's own items, so
        // the dialog brings the shell's: a capital first, then lower case
        function test_the_shell_keyboard_types_a_name() {
            hold(tab("Favorites"), 800);
            verify(find(dialog, "shellKeyboard").visible);
            mouseClick(find(dialog, "shellKey_g"));
            mouseClick(find(dialog, "shellKey_a"));
            mouseClick(find(dialog, "shellKey_m"));
            mouseClick(find(dialog, "shellKeyBackspace"));
            mouseClick(find(dialog, "shellKey_s"));
            mouseClick(find(dialog, "shellKeySymbols"));
            wait(50); // the keys are made again for the other layer
            mouseClick(find(dialog, "shellKey_2"));
            compare(field().text, "Gas2");
            mouseClick(find(dialog, "shellKeyDone"));
            verify(!dialog.visible);
            compare(config.labelOf("Favorites"), "Gas2");
        }

        function openRename() {
            hold(tab("Apps"), 800);
            verify(dialog.visible);
        }

        // two thumbs: the second key goes down before the first is up
        function test_keys_pressed_together_both_type() {
            openRename();
            var g = find(dialog, "shellKey_g"), a = find(dialog, "shellKey_a");
            var touch = touchEvent(launcher);
            touch.press(1, g).commit();
            touch.stationary(1).press(2, a).commit();
            touch.release(1, g).stationary(2).commit();
            touch.release(2, a).commit();
            compare(field().text, "Ga");
        }

        function test_a_finger_off_the_edge_of_a_key_still_types_it() {
            openRename();
            var g = find(dialog, "shellKey_g");
            mousePress(g, g.width / 2, 2);
            mouseMove(g, g.width / 2, -2);
            mouseRelease(g, g.width / 2, -2);
            compare(field().text, "G");
        }

        function test_a_held_backspace_repeats() {
            openRename();
            type("abcdefgh");
            var key = find(dialog, "shellKeyBackspace");
            mouseClick(key);
            compare(field().text, "abcdefg", "a tap deletes one");
            hold(key, 1000);
            verify(field().text.length < 5, field().text);
            var left = field().text;
            wait(300);
            compare(field().text, left, "and it stops with the finger");
        }

        function test_a_digit_first_leaves_the_capital() {
            openRename();
            mouseClick(find(dialog, "shellKeySymbols"));
            mouseClick(find(dialog, "shellKey_2"));
            mouseClick(find(dialog, "shellKeySymbols"));
            mouseClick(find(dialog, "shellKey_g"));
            mouseClick(find(dialog, "shellKey_a"));
            compare(field().text, "2Ga");
        }

        function test_the_keyboard_focus_goes_back() {
            launcher.forceActiveFocus();
            launcher.keyboardSelectionActive = false;
            openRename();
            verify(field().activeFocus);
            mouseClick(find(dialog, "shellKeyDone"));
            keyClick(Qt.Key_Down);
            verify(launcher.keyboardSelectionActive, "the launcher hears the arrows again");
        }

        SignalSpy {
            id: launchSpy
            target: launcher
            signalName: "startLaunchApplication"
        }
        function test_the_dialogs_keys_are_not_the_launchers() {
            launcher.forceActiveFocus();
            launcher.keyboardSelectionActive = false;
            openRename();
            keyClick(Qt.Key_Down);
            verify(!launcher.keyboardSelectionActive, "the arrows select nothing under it");
            dialog.finish(false, false);

            keyClick(Qt.Key_Down);
            verify(launcher.keyboardSelectionActive);
            launchSpy.clear();
            openRename();
            keyClick(Qt.Key_Return);
            verify(!dialog.visible);
            compare(launchSpy.count, 0, "Return keeps the name, and launches nothing");
        }

        function test_hiding_the_launcher_closes_the_dialog() {
            openRename();
            type("Games");
            launcher.state = "hidden";
            tryVerify(function() { return !launcher.visible; }, 2000);
            launcher.state = "visible";
            tryVerify(function() { return launcher.mapToItem(root, 0, 0).y === 0 && launcher.visible; }, 2000);
            verify(!dialog.visible);
            compare(config.labelOf("Apps"), "Games", "kept, as by a tap beside it");
        }

        function test_a_short_press_renames_nothing() {
            hold(tab("Apps"), 300);
            verify(!dialog.visible);
        }

        function test_tapping_beside_a_rename_keeps_it() {
            hold(tab("Downloads"), 800);
            type("Stuff");
            mouseClick(dialog, 5, 5); // above the panel: the keyboard is below it
            verify(!dialog.visible);
            compare(config.labelOf("Downloads"), "Stuff");
        }

        function test_a_hold_beside_the_tabs_adds_one_at_the_end() {
            var before = tabIds().length;
            addTab("Games");
            compare(tabIds().length, before + 1);
            var id = tabIds()[before];
            verify(config.isUserTab(id), id);
            compare(config.labelOf(id), "Games");
            compare(row.currentIndex, before, "the new tab is shown");
        }

        function test_moving_cancels_the_hold() {
            var area = find(launcher, "addTabArea");
            mousePress(area, 30, area.height / 2);
            mouseMove(area, 60, area.height / 2, 50);
            wait(750);
            mouseRelease(area, 60, area.height / 2);
            verify(!launcher.addTabShown);
        }

        function test_tapping_beside_a_new_tab_throws_it_away() {
            var before = tabIds().length;
            var area = find(launcher, "addTabArea");
            hold(area, 750);
            launcher.newTab();
            verify(dialog.visible);
            mouseClick(dialog, 5, 5);
            compare(tabIds().length, before);
        }

        function test_six_tabs_at_most() {
            addTab("One");
            addTab("Two");
            verify(!config.canAddTab);
            compare(find(launcher, "addTabArea").width, 0, "no room to add a seventh");
            launcher.newTab();
            verify(!dialog.visible);
        }

        function test_deleting_a_tab_sends_its_apps_to_the_first() {
            addTab("Games");
            var id = config.userTabs[0].tabId;
            config.setLayouts([{tab: id, appIds: ["com.palm.app.calendar"]}]);
            hold(tab(id), 800);
            var trash = find(dialog, "tabDeleteButton");
            verify(trash.visible, "a tab the user added can be deleted");
            mouseClick(trash);
            verify(!dialog.visible);
            verify(tabIds().indexOf(id) < 0, "gone");
            compare(config.placementOf("com.palm.app.calendar").tab, "Apps");
            verify(row.currentIndex < tabIds().length);
        }
    }
}
