import QtQuick
import qs

// A floating text bubble that is as wide as its text (up to `maxTextWidth`) and as tall as it wraps (up to
// `maxTextHeight`, then it scrolls). `follow`: a long text scrolls along as it is written.
Rectangle {
    id: bubble

    property string text
    property color textColor: Theme.on_surface
    property bool italic: false
    property int pixelSize: 16
    property int maxTextWidth: 280
    property int maxTextHeight: 300
    property bool follow: false
    property string tail: "" // "left" or "right": that bottom corner is square, like a speech bubble's point
    readonly property int pad: 14
    readonly property real textWidth: Math.min(Math.ceil(metrics.advanceWidth) + 2, maxTextWidth)

    implicitWidth: textWidth + 2 * pad
    implicitHeight: Math.min(label.implicitHeight, maxTextHeight) + 2 * pad
    radius: 20
    bottomLeftRadius: tail === "left" ? 0 : radius
    bottomRightRadius: tail === "right" ? 0 : radius
    color: Theme.surface_container
    border.width: 1
    border.color: Theme.outline_variant
    layer.enabled: true
    layer.effect: SoftShadow {}

    // the text on one line, to know how wide it wants to be
    TextMetrics {
        id: metrics

        font: label.font
        text: bubble.text.replace(/\s+/g, " ")
    }

    Flickable {
        id: scroller

        anchors.fill: parent
        anchors.margins: bubble.pad
        contentHeight: label.implicitHeight
        interactive: contentHeight > height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        onContentHeightChanged: if (bubble.follow && contentHeight > height)
            contentY = contentHeight - height

        Text {
            id: label

            width: bubble.textWidth
            text: bubble.text
            wrapMode: Text.Wrap
            color: bubble.textColor
            font.family: Theme.uiFont
            font.pixelSize: bubble.pixelSize
            font.italic: bubble.italic
            lineHeight: 1.12
        }
    }
}
