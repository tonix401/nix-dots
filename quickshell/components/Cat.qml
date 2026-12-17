import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import qs
import "CatEngine.js" as Engine

// The cat avatar drawn from its rig (~/.config/cat/rig.json, built from rig.svg; see SPEC.md there),
// in the theme's primary color. `expression` picks one of the rig's expressions; `act("hop" | "jolt",
// count)` plays a motion; `press(true/false)` squishes it while held and lets it boing back; `voice`
// ([active, open, wide, round], from Pet) makes it sing along.
//
// All the animation is CatEngine.js (generated from ~/.config/cat/engine.js, shared with the
// browser preview): each frame it returns part matrices, moved paths and opacities, and this only
// draws them.
Item {
    id: root

    property string expression: "neutral"
    property color color: Theme.primary
    property bool squished: false // held squished while true; boings back when it turns false
    property var voice: [0, 0, 0, 0]
    // A face for the cat to wear (Kitty Cam's tracking pose: yaw, pitch, roll, brow, open/wide/round, …, see
    // SPEC.md): the head turns in 3D and the mouth follows it. `restMouth`: the expression's own mouth shows
    // while the lips are closed. `trackBlink: false` keeps the idle blinks.
    property var pose: null
    property bool restMouth: false
    property bool trackBlink: true
    property real blinkLength: 0.16 // seconds one idle blink takes
    property bool curveRenderer: true // false: the geometry renderer, which copes better with paths that change every frame (a turned head)
    property bool blinkClosed: false // blink by fading to closed eyes: a squashed eye breaks up on the turned 3D head
    property int fps: 12
    // A backing behind the cat's own silhouette (the head's outline, ears included, and the body's strokes
    // chained into a closed shape), not around it: `backing` in `backingOpacity`, e.g. the terminal's background look.
    property color backing: "transparent"
    property real backingOpacity: 1

    property var rig: null
    property var engine: null // the engine's state
    property var frame: ({
            worlds: {},
            paths: {},
            variantOpacity: {},
            partOpacity: {},
            shapeOpacity: {}
        })
    readonly property var canvas: rig?.canvas ?? [0, 0, 1, 1]

    // The geometry renderer has no antialiasing of its own.
    layer.enabled: !curveRenderer
    layer.samples: 4

    implicitWidth: 200
    implicitHeight: implicitWidth * canvas[3] / canvas[2]

    function act(motion, count) {
        if (engine)
            Engine.CatEngine.act(engine, motion, count ?? 1);
    }
    function press(down) {
        if (engine)
            Engine.CatEngine.press(engine, down);
    }
    // The body shown now, and where its strokes reach (x0, y0, x1, y1, in the body's own coordinates).
    readonly property string bodyVariant: {
        let best = "", top = 0;
        for (const v in rig?.parts.body.variants ?? ({})) {
            const o = frame.variantOpacity["body/" + v] ?? 0;
            if (o > top) {
                top = o;
                best = v;
            }
        }
        return best;
    }
    // The body's silhouette as one closed path: its strokes (moved as drawn), chained end to start by
    // nearest ends, the gaps bridged by straight lines (the top, under the head, closes the same way). A body
    // drawn as one long outline is used as it is.
    readonly property string bodyBacking: {
        const strokes = [];
        const shapes = rig?.parts.body.variants[bodyVariant] ?? [];
        for (let i = 0; i < shapes.length; i++) {
            const nums = (frame.paths.body?.[bodyVariant]?.[i] ?? shapes[i].d).replace(/[A-Za-z]/g, " ").trim().split(/\s+/).map(Number);
            const pts = [];
            for (let k = 0; k + 1 < nums.length; k += 2)
                pts.push([nums[k], nums[k + 1]]);
            if (pts.length >= 4)
                strokes.push(pts);
        }
        if (strokes.length === 0)
            return "";
        const dist = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
        const wide = strokes.find(p => Math.abs(p[p.length - 1][0] - p[0][0]) > 60);
        const rest = wide ? [wide] : strokes;
        rest.sort((a, b) => a[0][0] - b[0][0]);
        let chain = rest.shift();
        const first = chain[0];
        let d = "M " + first.join(" ");
        const draw = pts => {
            for (let k = 1; k + 2 < pts.length; k += 3)
                d += " C " + pts[k].join(" ") + " " + pts[k + 1].join(" ") + " " + pts[k + 2].join(" ");
        };
        draw(chain);
        while (rest.length > 0) {
            const end = chain[chain.length - 1];
            let best = 0, flip = false, gap = 1e9;
            rest.forEach((p, i) => {
                if (dist(end, p[0]) < gap) {
                    gap = dist(end, p[0]);
                    best = i;
                    flip = false;
                }
                if (dist(end, p[p.length - 1]) < gap) {
                    gap = dist(end, p[p.length - 1]);
                    best = i;
                    flip = true;
                }
            });
            chain = rest.splice(best, 1)[0];
            if (flip)
                chain = chain.slice().reverse(); // reversing the points reverses a cubic path
            d += " L " + chain[0].join(" ");
            draw(chain);
        }
        // the top edge is raised a little so it overlaps the head's fill: no seam where the two meet
        const last = chain[chain.length - 1];
        return d + " L " + last[0] + " " + (last[1] - 1.2) + " L " + first[0] + " " + (first[1] - 1.2) + " Z";
    }

    function matrix(m) {
        return m ? Qt.matrix4x4(m[0], m[2], 0, m[4], m[1], m[3], 0, m[5], 0, 0, 1, 0, 0, 0, 0, 1) : Qt.matrix4x4();
    }

    onExpressionChanged: if (engine)
        Engine.CatEngine.setExpression(engine, expression)
    onSquishedChanged: press(squished)
    onVoiceChanged: if (engine)
        Engine.CatEngine.voice(engine, voice)
    onPoseChanged: if (engine)
        Engine.CatEngine.track(engine, pose)

    FileView {
        path: Quickshell.env("HOME") + "/.config/cat/rig.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            // build.py may be caught mid-write: keep the last rig until the file parses.
            try {
                const rig = JSON.parse(text());
                root.engine = Engine.CatEngine.create(rig, root.expression);
                Engine.CatEngine.press(root.engine, root.squished);
                Engine.CatEngine.voice(root.engine, root.voice);
                root.engine.restMouth = root.restMouth;
                root.engine.trackBlink = root.trackBlink;
                root.engine.blinkLen = root.blinkLength;
                root.engine.blinkClosed = root.blinkClosed;
                Engine.CatEngine.track(root.engine, root.pose);
                root.rig = rig;
                root.frame = Engine.CatEngine.step(root.engine, 0);
            } catch (e) {}
        }
    }

    // 12 fps by default, not every frame: each step rewrites the rig's paths and redraws them; per frame (~60 Hz)
    // that kept qs at ~36% CPU, at 12 fps it's ~14%. A cat that talks (the voice card's) runs faster.
    Timer {
        property double last: 0
        interval: 1000 / root.fps
        repeat: true
        running: root.visible && root.engine !== null
        onRunningChanged: last = 0
        onTriggered: {
            const now = Date.now();
            root.frame = Engine.CatEngine.step(root.engine, Math.min(last ? (now - last) / 1000 : interval / 1000, 0.1));
            last = now;
        }
    }

    // The rig's coordinates, scaled into this item.
    Item {
        transform: Matrix4x4 {
            readonly property real s: root.width / root.canvas[2]
            matrix: Qt.matrix4x4(s, 0, 0, -root.canvas[0] * s, 0, s, 0, -root.canvas[1] * s, 0, 0, 1, 0, 0, 0, 0, 1)
        }

        // the backing: the head's silhouette (the engine gives it while the head is turned in 3D) and the
        // body's (its strokes chained into one closed path, whose top hides under the head)
        Item {
            visible: root.backing.a > 0
            opacity: root.backingOpacity

            Item {
                transform: Matrix4x4 {
                    matrix: root.matrix(root.frame.worlds["body"])
                }

                Shape {
                    preferredRendererType: root.curveRenderer ? Shape.CurveRenderer : Shape.GeometryRenderer

                    ShapePath {
                        strokeColor: "transparent"
                        strokeWidth: -1
                        fillColor: root.backing
                        fillRule: ShapePath.WindingFill

                        PathSvg {
                            path: root.bodyBacking
                        }
                    }
                }
            }
            Item {
                transform: Matrix4x4 {
                    matrix: root.matrix(root.frame.worlds["head"])
                }

                Shape {
                    preferredRendererType: root.curveRenderer ? Shape.CurveRenderer : Shape.GeometryRenderer

                    ShapePath {
                        strokeColor: "transparent"
                        strokeWidth: -1
                        fillColor: root.backing

                        PathSvg {
                            path: root.frame.outline ?? ""
                        }
                    }
                }
            }
        }

        Repeater {
            model: root.rig?.order ?? []

            Item {
                id: partItem
                required property string modelData
                readonly property var part: root.rig.parts[modelData]

                opacity: root.frame.partOpacity[modelData] ?? 1
                visible: opacity > 0.01
                transform: Matrix4x4 {
                    matrix: root.matrix(root.frame.worlds[partItem.modelData])
                }

                Repeater {
                    model: Object.keys(partItem.part.variants)

                    Item {
                        id: variantItem
                        required property string modelData
                        readonly property var shapes: partItem.part.variants[modelData]
                        readonly property var moved: root.frame.paths[partItem.modelData]?.[modelData]

                        opacity: root.frame.variantOpacity[partItem.modelData + "/" + modelData] ?? 0
                        visible: opacity > 0.01

                        Repeater {
                            model: variantItem.shapes.length

                            Shape {
                                required property int index
                                readonly property var shape: variantItem.shapes[index]

                                preferredRendererType: root.curveRenderer ? Shape.CurveRenderer : Shape.GeometryRenderer
                                opacity: root.frame.shapeOpacity[partItem.modelData + "/" + index] ?? 1

                                ShapePath {
                                    strokeColor: shape.stroke ? root.color : "transparent"
                                    strokeWidth: shape.stroke ? 2 : -1
                                    fillColor: shape.fill ? Qt.alpha(root.color, shape.alpha) : "transparent"
                                    fillRule: shape.evenodd ? ShapePath.OddEvenFill : ShapePath.WindingFill
                                    capStyle: ShapePath.RoundCap
                                    joinStyle: shape.join === "round" ? ShapePath.RoundJoin : ShapePath.MiterJoin

                                    PathSvg {
                                        path: variantItem.moved?.[index] ?? shape.d
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
