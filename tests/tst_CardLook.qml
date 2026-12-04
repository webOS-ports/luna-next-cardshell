import QtQuick 2.0

/*
 * A phone: cards at 0.617 of the view and side groups at 0.571, 10 px
 * between groups, as on webOS 2.2.4, no shadows under the launcher, nothing
 * dimmed. The test body is CardLookCase.qml.
 */
CardLookCase {
    name: "CardLook"
    activeScale: 0.617
    sideScale: 0.571
    reorderEdge: 0.2
    gap: 10
}
