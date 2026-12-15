import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import QtGraphs

ScrollView {
    id: page

    required property Look look

    contentWidth: availableWidth

    ColumnLayout {
        width: page.availableWidth
        spacing: 12

        GridLayout {
            Layout.fillWidth: true
            columns: width < 820 ? 1 : 2
            uniformCellWidths: true
            columnSpacing: 12
            rowSpacing: 12

            Panel {
                look: page.look
                heading: Computer.cpu_heading
                HistoryPlot { look: page.look; values: Computer.cpu.values; end: 100 }
            }
            Panel {
                look: page.look
                heading: Computer.cores_heading
                Plot {
                    look: page.look
                    axisX: BarCategoryAxis { categories: Computer.core_names.values; gridVisible: false; lineVisible: false }
                    axisY: ValueAxis { max: 100; tickInterval: 25; labelDecimals: 0; subGridVisible: false; lineVisible: false }
                    BarSeries {
                        barDelegate: Rectangle {
                            property color barColor // set by the series
                            color: barColor
                            topLeftRadius: Math.min(3, height)
                            topRightRadius: Math.min(3, height)
                        }
                        BarSet { color: page.look.first; values: Computer.cores.values }
                    }
                }
            }
            Panel {
                look: page.look
                heading: Computer.memory_heading
                HistoryPlot { look: page.look; values: Computer.memory.values; end: Computer.memory_total }
            }
            Panel {
                look: page.look
                heading: Computer.commit_heading
                HistoryPlot { look: page.look; values: Computer.commit.values; end: Computer.commit_limit }
            }
            Panel {
                look: page.look
                heading: Computer.disk_heading
                Legend { id: disk; look: page.look; first: "Read"; second: "Write" }
                HistoryPlot {
                    Layout.preferredHeight: 122
                    look: page.look
                    
                    values: Computer.disk_read.values
                    others: Computer.disk_write.values
                    end: Computer.disk_end
                    firstVisible: disk.firstVisible
                    secondVisible: disk.secondVisible
                }
            }
            Panel {
                look: page.look
                heading: Computer.net_heading
                Legend { id: net; look: page.look; first: "In"; second: "Out" }
                HistoryPlot {
                    Layout.preferredHeight: 122
                    look: page.look
                    
                    values: Computer.net_in.values
                    others: Computer.net_out.values
                    end: Computer.net_end
                    firstVisible: net.firstVisible
                    secondVisible: net.secondVisible
                }
            }
        }
        Repeater {
            model: Computer.gpus
            Panel {
                id: card
                required property computerGpusRow modelData
                look: page.look
                heading: modelData.name
                RowLayout {
                    spacing: 12
                    Sparkline { values: card.modelData.used; color: page.look.first }
                    Label { text: card.modelData.memory; Layout.fillWidth: true; elide: Text.ElideRight }
                }
            }
        }
        Label {
            text: "The last 60 samples, the newest at the right. CPU in %, memory and commit in GiB, disk and network in MiB/s."
            color: page.look.quiet
            font.pixelSize: 12
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
    }
}
