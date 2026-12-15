import QtQuick
import QtQuick.Shapes

Window {
    id: window

    readonly property var scenes: ["line", "500 circles", "2000 circles", "one of 2000"]
    readonly property var painters: ["nothing", "Drawing", "Canvas", "Shapes"]
    readonly property int steps: 40
    property int run: 0
    property int left: 0
    property real started
    property real inRoc

    width: 740
    height: 600
    visible: true

    function begin() {
        Bench.choose(scenes[Math.floor(run / painters.length)])
        painter.sourceComponent = [null, drawing, canvas, shapes][run % painters.length]
        left = steps + 5 // the first few don't count
    }
    Component.onCompleted: begin()

    onFrameSwapped: {
        if (run === scenes.length * painters.length)
            return
        if (left === steps) {
            started = Date.now()
            inRoc = 0
        }
        if (left-- === 0) {
            const total = (Date.now() - started) / steps
            results.text += "    " + scenes[Math.floor(run / painters.length)] + ", " + painters[run % painters.length] + ": "
                + total.toFixed(1) + " ms a frame, " + (inRoc / steps).toFixed(1) + " of them for the message to Roc\n"
            if (++run === scenes.length * painters.length) 
                finished.text = "finished"
            else
                begin()
        }
        const before = Date.now()
        Bench.step()
        inRoc += Date.now() - before
        ticker.width = 1 + left % 2 // a frame also when nothing is painted
    }

    Rectangle { id: ticker; width: 1; height: 1 }
    Loader { id: painter; width: 720; height: 260 }
    Text { id: results; y: 270; onTextChanged: () => console.log(text.trim().split("\n").pop()) }
    Text { id: finished; y: 560 }

    Component {
        id: drawing
        Drawing { shapes: Bench.shapes }
    }
    Component {
        id: canvas
        Canvas {
            id: paper
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                for (const shape of Bench.shapes.values) {
                    ctx.beginPath()
                    if (shape.Polyline) {
                        const { xs, ys } = shape.Polyline[0]
                        for (let i = 0; i < xs.length; ++i)
                            ctx.lineTo(xs[i], ys[i])
                        ctx.strokeStyle = shape.Polyline[1][0].Stroke[0]
                        ctx.lineWidth = shape.Polyline[1][0].Stroke[1]
                    } else {
                        const { x, y, r } = shape.Circle[0]
                        ctx.arc(x, y, r, 0, 2 * Math.PI)
                        ctx.fillStyle = shape.Circle[1][0].Fill
                        ctx.fill()
                        ctx.strokeStyle = shape.Circle[1][1].Stroke[0]
                    }
                    ctx.stroke()
                }
            }
            Connections {
                target: Bench.shapes
                function onValuesChanged() { paper.requestPaint() }
            }
        }
    }
    Component {
        id: shapes
        Item {
            Repeater {
                model: Bench.shapes
                delegate: Loader {
                    id: shape
                    required property var modelData
                    sourceComponent: modelData.Polyline ? polyline : circle
                    Component {
                        id: polyline
                        Shape {
                            ShapePath {
                                strokeColor: shape.modelData.Polyline[1][0].Stroke[0]
                                strokeWidth: 1.5
                                fillColor: "transparent"
                                PathPolyline {
                                    path: {
                                        const { xs, ys } = shape.modelData.Polyline[0]
                                        return Array.from(xs, (x, i) => Qt.point(x, ys[i]))
                                    }
                                }
                            }
                        }
                    }
                    // A Shape per circle takes seconds; a Rectangle is the fastest there is.
                    Component {
                        id: circle
                        Rectangle {
                            x: shape.modelData.Circle[0].x - 4
                            y: shape.modelData.Circle[0].y - 4
                            width: 8
                            height: 8
                            radius: 4
                            color: shape.modelData.Circle[1][0].Fill
                            border.color: shape.modelData.Circle[1][1].Stroke[0]
                        }
                    }
                }
            }
        }
    }
}
