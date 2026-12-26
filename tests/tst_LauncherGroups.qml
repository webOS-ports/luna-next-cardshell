import QtQuick 2.15
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * webOS CE's app groups (LunaCE reorderablepage.cpp, groupicon.cpp,
 * groupoverlay.cpp): an app dragged so that it stays over the middle of
 * another icon for 300 ms makes a group with it, named "Group", or joins the
 * group it is over; a quicker pass reorders as before. A group opens into a
 * panel of its members: a tap launches one, a hold of 700 ms puts it back on
 * the page, a tap on the name renames the group, and a group down to one
 * member is that app again.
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
            append({ id: "com.palm.app.notes", title: "Memos", icon: "", category: "" });
            append({ id: "com.palm.app.photos", title: "Photos", icon: "", category: "" });
        }
    }

    FullLauncher {
        id: launcher
        width: 800; height: 600
        commonAppsModel: apps
    }

    SignalSpy { id: launchSpy; target: launcher; signalName: "startLaunchApplication" }

    TestCase {
        name: "LauncherGroups"
        when: windowShown

        property var config: launcher.launcherTabConfig
        property var overlay: null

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
        // the icon in the grid for that app or group id
        function icon(id, item) {
            item = item || launcher;
            if (item.modelId === id && item.visible && !item.draggingActive && item.modelIndex >= 0)
                return item;
            var kids = item.children || [];
            for (var i = 0; i < kids.length; ++i) {
                var found = icon(id, kids[i]);
                if (found)
                    return found;
            }
            return null;
        }
        function centre(item) {
            return item.mapToItem(launcher, launcher.webOSCellWidth / 2, launcher.webOSCellHeight / 2);
        }
        function groupIds() { return Object.keys(config.groups); }

        // the icon being carried
        function dragged(item) {
            item = item || launcher;
            if (item.draggingActive === true)
                return item;
            var kids = item.children || [];
            for (var i = 0; i < kids.length; ++i) {
                var found = dragged(kids[i]);
                if (found)
                    return found;
            }
            return null;
        }

        // In edit mode a press picks an icon up at once; it is carried in
        // steps until the icon itself - which trails the finger by the drag
        // threshold - is at the point given by where(), kept there for dwell
        // ms and let go
        function carry(fromId, where, dwell) {
            launcher.isEditionActive = true;
            wait(50);
            var from = centre(icon(fromId)), to = where();
            mousePress(launcher, from.x, from.y);
            var steps = 12;
            for (var i = 1; i <= steps; ++i) {
                mouseMove(launcher, from.x + (to.x - from.x) * i / steps, from.y + (to.y - from.y) * i / steps);
                wait(16);
            }
            var finger = to;
            for (var n = 0; n < 3; ++n) {
                var aim = where(), at = centre(dragged());
                finger = Qt.point(finger.x + aim.x - at.x, finger.y + aim.y - at.y);
                mouseMove(launcher, finger.x, finger.y);
                wait(16);
            }
            wait(dwell);
            mouseRelease(launcher, finger.x, finger.y);
            wait(300);  // the layout is saved a moment later, and the tab rebuilds
        }
        function dragOnto(fromId, toId, dwell) {
            var last = null;
            carry(fromId, function() {
                // the target may have moved out of the way of the placeholder: follow it
                var target = icon(toId);
                if (target) last = centre(target);
                return last;
            }, dwell);
        }
        function endEdit() {
            launcher.isEditionActive = false;
            wait(250);  // the drag's release guard
        }

        function init() {
            launcher.state = "visible";
            config.groups = ({});
            config.placements = ({});
            launcher.isEditionActive = false;
            tryVerify(function() { return !!icon("com.palm.app.email") && !!icon("com.palm.app.calendar"); }, 3000);
            overlay = find(launcher, "groupOverlay");
            launchSpy.clear();
            wait(500);  // the launcher opening
        }
        function cleanup() {
            if (overlay) overlay.close();
            wait(200);
        }

        function makeGroup() {
            dragOnto("com.palm.app.calendar", "com.palm.app.email", 450);
            tryVerify(function() { return groupIds().length === 1; }, 2000);
            endEdit();
            return groupIds()[0];
        }

        function test_staying_over_an_icon_makes_a_group() {
            var g = makeGroup();
            compare(config.groups[g].name, "Group");
            compare(config.groups[g].members, ["com.palm.app.email", "com.palm.app.calendar"]);
            tryVerify(function() { return !!icon(g); }, 2000);
            verify(icon(g).isGroup);
            compare(icon("com.palm.app.email"), null);
            compare(icon("com.palm.app.calendar"), null);
            verify(!!icon("com.palm.app.notes"));
        }

        function test_resting_on_the_edge_of_a_cell_still_reorders() {
            // outside the middle 60 % of the next icon but one, on its far side
            var photos = centre(icon("com.palm.app.photos"));
            var to = Qt.point(photos.x + launcher.webOSCellWidth * 0.4, photos.y);
            carry("com.palm.app.calendar", function() { return to; }, 400);
            endEdit();
            compare(groupIds().length, 0);
            verify(config.placements["com.palm.app.calendar"].pos > config.placements["com.palm.app.photos"].pos,
                   "calendar did not move past photos");
        }

        function test_the_dragged_icons_place_stays_empty() {
            launcher.isEditionActive = true;
            wait(50);
            var from = centre(icon("com.palm.app.calendar"));
            mousePress(launcher, from.x, from.y);
            for (var i = 1; i <= 6; ++i) { mouseMove(launcher, from.x + i * 4, from.y + i * 2); wait(16); }
            wait(150);
            var placeholder = find(launcher, "launcherDragPlaceholder");
            verify(!!placeholder, "no placeholder in the grid");
            verify(!placeholder.visible, "the placeholder is drawn");
            mouseRelease(launcher, from.x + 24, from.y + 12);
            wait(300);
            endEdit();
        }

        function test_making_a_group_does_not_rebuild_the_page() {
            var notes = icon("com.palm.app.notes");
            dragOnto("com.palm.app.calendar", "com.palm.app.email", 450);
            tryVerify(function() { return groupIds().length === 1; }, 2000);
            verify(!!icon(groupIds()[0]));
            // the same delegate: the tab was not cleared and filled again on the
            // drop (leaving edit mode still rebuilds it, as it always has)
            verify(icon("com.palm.app.notes") === notes, "the page was rebuilt");
            endEdit();
        }

        function test_a_quick_pass_does_not_make_a_group() {
            dragOnto("com.palm.app.calendar", "com.palm.app.email", 0);
            endEdit();
            compare(groupIds().length, 0);
            verify(!!icon("com.palm.app.email"));
            verify(!!icon("com.palm.app.calendar"));
        }

        function test_an_app_dropped_on_a_group_joins_it() {
            var g = makeGroup();
            tryVerify(function() { return !!icon(g); }, 2000);
            dragOnto("com.palm.app.notes", g, 450);
            endEdit();
            compare(config.groups[g].members, ["com.palm.app.email", "com.palm.app.calendar", "com.palm.app.notes"]);
            compare(icon("com.palm.app.notes"), null);
            compare(JSON.parse(icon(g).modelMembers).length, 3);
        }

        function test_a_group_is_not_dropped_into_another_icon() {
            var g = makeGroup();
            tryVerify(function() { return !!icon(g); }, 2000);
            dragOnto(g, "com.palm.app.notes", 450);
            endEdit();
            compare(groupIds().length, 1);
            verify(!!icon("com.palm.app.notes"));
            verify(!!icon(g));
        }

        function test_a_group_opens_and_a_tap_launches_a_member() {
            var g = makeGroup();
            tryVerify(function() { return !!icon(g); }, 2000);
            var c = centre(icon(g));
            mouseClick(launcher, c.x, c.y - launcher.webOSCellHeight * 0.15);
            tryVerify(function() { return overlay.showing && overlay.progress === 1; }, 1000);
            compare(find(overlay, "groupTitle").text, "Group");
            var member = find(overlay, "groupMember_com.palm.app.calendar");
            verify(!!member);
            mouseClick(member, member.width / 2, member.height / 2);
            compare(launchSpy.count, 1);
            compare(launchSpy.signalArguments[0][0], "com.palm.app.calendar");
            tryVerify(function() { return !overlay.showing; }, 1000);
        }

        function test_a_tap_beside_the_panel_closes_it() {
            var g = makeGroup();
            tryVerify(function() { return !!icon(g); }, 2000);
            var c = centre(icon(g));
            mouseClick(launcher, c.x, c.y - launcher.webOSCellHeight * 0.15);
            tryVerify(function() { return overlay.showing && overlay.progress === 1; }, 1000);
            mouseClick(overlay, 5, 5);
            tryVerify(function() { return !overlay.showing; }, 1000);
            compare(launchSpy.count, 0);
        }

        function test_holding_a_member_puts_it_back_and_dissolves_a_pair() {
            var g = makeGroup();
            tryVerify(function() { return !!icon(g); }, 2000);
            var c = centre(icon(g));
            mouseClick(launcher, c.x, c.y - launcher.webOSCellHeight * 0.15);
            tryVerify(function() { return overlay.showing && overlay.progress === 1; }, 1000);
            var member = find(overlay, "groupMember_com.palm.app.calendar");
            mousePress(member, member.width / 2, member.height / 2);
            wait(800);
            mouseRelease(member, member.width / 2, member.height / 2);
            compare(launchSpy.count, 0);
            tryVerify(function() { return !overlay.showing; }, 1000);
            compare(groupIds().length, 0);
            wait(200);
            tryVerify(function() { return !!icon("com.palm.app.email") && !!icon("com.palm.app.calendar"); }, 2000);
            compare(icon(g), null);
        }

        function test_holding_a_member_of_three_keeps_the_group() {
            var g = makeGroup();
            tryVerify(function() { return !!icon(g); }, 2000);
            dragOnto("com.palm.app.notes", g, 450);
            endEdit();
            var c = centre(icon(g));
            mouseClick(launcher, c.x, c.y - launcher.webOSCellHeight * 0.15);
            tryVerify(function() { return overlay.showing && overlay.progress === 1; }, 1000);
            var member = find(overlay, "groupMember_com.palm.app.email");
            // the panel lays its members out again once one has gone: let go over the panel
            var at = member.mapToItem(overlay, member.width / 2, member.height / 2);
            mousePress(overlay, at.x, at.y);
            wait(800);
            mouseRelease(overlay, at.x, at.y);
            verify(overlay.showing);
            compare(config.groups[g].members, ["com.palm.app.calendar", "com.palm.app.notes"]);
            compare(overlay.members.length, 2);
            wait(200);
            tryVerify(function() { return !!icon("com.palm.app.email"); }, 2000);
        }

        function test_tapping_the_name_renames_the_group() {
            var g = makeGroup();
            tryVerify(function() { return !!icon(g); }, 2000);
            var c = centre(icon(g));
            mouseClick(launcher, c.x, c.y - launcher.webOSCellHeight * 0.15);
            tryVerify(function() { return overlay.showing && overlay.progress === 1; }, 1000);
            var title = find(overlay, "groupTitle");
            mouseClick(title, title.width / 2, title.height / 2);
            var dialog = find(launcher, "tabNameDialog");
            tryVerify(function() { return dialog.visible; }, 1000);
            var field = find(dialog, "tabNameField");
            field.selectAll();
            keyClick("G"); keyClick("a"); keyClick("m"); keyClick("e"); keyClick("s");
            keyClick(Qt.Key_Return);
            compare(config.groups[g].name, "Games");
            compare(title.text, "Games");
            compare(icon(g).modelTitle, "Games");
        }

        function test_a_group_survives_the_tab_rebuilding() {
            var g = makeGroup();
            // what a restart does: the tab is filled again from the saved configuration
            config.placements = JSON.parse(JSON.stringify(config.placements));
            wait(100);
            tryVerify(function() { return !!icon(g); }, 2000);
            compare(JSON.parse(icon(g).modelMembers).map(function(m) { return m.id; }),
                    ["com.palm.app.email", "com.palm.app.calendar"]);
            compare(icon("com.palm.app.email"), null);
        }
    }
}
