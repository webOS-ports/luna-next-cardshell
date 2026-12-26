import QtQuick 2.0

/*
 * A phone: cards at the Pre3's ratios worked out for the view as webOS did
 * (0.659 and 0.61 of the space under the status bar less 48 px for Just
 * Type; 0.617 and 0.571 on the Pre3's own screen), 10 px between groups as
 * on webOS 2.2.4, no shadows under the launcher, nothing dimmed. The test
 * body is CardLookCase.qml.
 */
CardLookCase {
    name: "CardLook"
    // the view is 800 px tall, a grid unit 10 px, no status bar above it
    activeScale: (800 - 48) * 0.659 / 800
    sideScale: (800 - 48) * 0.61 / 800
    reorderEdge: 0.2
    gap: 10
}
