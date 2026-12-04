import QtQuick 2.0

/*
 * A tablet: cards at 0.5145 of the view and side groups at 0.4677, 30 px
 * between groups and every card but the active one dimmed, as on LunaCE's
 * TouchPad, no shadows under the launcher. Its own file because
 * the profile is process-wide (see run-tests.sh). The test body is
 * CardLookCase.qml.
 */
CardLookCase {
    name: "CardLookTablet"
    profile: "tp"
    activeScale: 0.5145
    sideScale: 0.4677
    reorderEdge: (1 - 0.5145) / 2
    heldShadow: true
    gap: 30
    dims: true
}
