/*
    SPDX-FileCopyrightText: 2012-2016 Eike Hein <hein@kde.org>

    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick

import org.kde.taskmanager as TaskManager
import org.kde.plasma.plasmoid
import "code/TaskTools.js" as TaskTools

DropArea {
    id: dropArea
    signal urlsDropped(var urls)

    property Item target
    property Item ignoredItem
    property Item hoveredItem
    property bool isGroupDialog: false
    property bool moved: false

    property alias handleWheelEvents: wheelHandler.handleWheelEvents

    //ignore anything that is neither internal to TaskManager or a URL list
    onEntered: event => {
        if (event.formats.indexOf("text/x-plasmoidservicename") >= 0) {
            event.accepted = false;
        }
        if (target.animating) { // Not all targets have an animating property
            target.animating = false;
        }
    }

    onPositionChanged: event => {
        if (target.animating) {
            return;
        }

        const targetPos = dropArea.mapToItem(target, event.x, event.y);

        let above;
        if (isGroupDialog) {
            above = target.itemAt(targetPos.x, targetPos.y);
        } else {
            above = target.childAt(targetPos.x, targetPos.y);
            if (!above && target.width > 0 && target.height > 0) {
                const clampedX = Math.max(1, Math.min(target.width - 1, targetPos.x));
                const clampedY = Math.max(1, Math.min(target.height - 1, targetPos.y));
                if (tasks.vertical) {
                    if (targetPos.y >= 0 && targetPos.y <= target.height) {
                        above = target.childAt(clampedX, targetPos.y);
                    }
                } else {
                    if (targetPos.x >= 0 && targetPos.x <= target.width) {
                        above = target.childAt(targetPos.x, clampedY);
                    }
                }
            }
        }

        if (!above || above.index === undefined || !above.model) {
            hoveredItem = null;
            activationTimer.stop();

            return;
        }

        // Prevent rapid back-and-forth swap oscillation when moving across items
        // of differing widths (e.g. divider task or variable-width delegates).
        if (above === ignoredItem) {
            return;
        } else if (above !== tasks.dragSource) {
            ignoredItem = null;
        }

        if (tasksModel.sortMode === TaskManager.TasksModel.SortManual && tasks.dragSource) {
            // Reject drags between different TaskList instances.
            if (tasks.dragSource.parent !== above.parent) {
                return;
            }

            // When launchers and windows are separated, don't repeatedly invoke
            // invalid moves across the pinned/unpinned boundary.
            if (!isGroupDialog && tasksModel.separateLaunchers && tasks.dragSource.isPinned !== above.isPinned) {
                return;
            }

            const insertAt = above.index;

            if (tasks.dragSource !== above && tasks.dragSource.index !== insertAt) {
                if (tasks.groupDialog) {
                    tasksModel.move(tasks.dragSource.index, insertAt,
                        tasksModel.makeModelIndex(tasks.groupDialog.visualParent.index));
                } else {
                    tasksModel.move(tasks.dragSource.index, insertAt);
                }

                ignoredItem = above;
                ignoreItemTimer.restart();
            }
        } else if (!tasks.dragSource && hoveredItem !== above) {
            hoveredItem = above;
            activationTimer.restart();
        }
    }

    onExited: {
        hoveredItem = null;
        activationTimer.stop();
    }

    onDropped: event => {
        // Reject internal drops.
        if (event.formats.indexOf("application/x-orgkdeplasmataskmanager_taskbuttonitem") >= 0) {
            event.accepted = false;
            return;
        }

        // Reject plasmoid drops.
        if (event.formats.indexOf("text/x-plasmoidservicename") >= 0) {
            event.accepted = false;
            return;
        }

        if (event.hasUrls) {
            urlsDropped(event.urls);
            return;
        }
    }

    Connections {
        target: tasks

        function onDragSourceChanged(): void {
            if (!dragSource) {
                dropArea.ignoredItem = null;
                ignoreItemTimer.stop();
            }
        }
    }

    Timer {
        id: ignoreItemTimer

        repeat: false
        interval: 250

        onTriggered: {
            dropArea.ignoredItem = null;
        }
    }

    Timer {
        id: activationTimer

        interval: 250
        repeat: false

        onTriggered: {
            if (parent.hoveredItem.model.IsGroupParent) {
                TaskTools.createGroupDialog(parent.hoveredItem, tasks);
            } else if (!parent.hoveredItem.model.IsLauncher) {
                tasksModel.requestActivate(parent.hoveredItem.modelIndex());
            }
        }
    }

    WheelHandler {
        id: wheelHandler

        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

        property bool handleWheelEvents: true

        enabled: handleWheelEvents && Plasmoid.configuration.wheelEnabled !== 0

        onWheel: event => {
            // magic number 15 for common "one scroll"
            // See https://doc.qt.io/qt-6/qml-qtquick-wheelhandler.html#rotation-prop
            let increment = 0;
            while (rotation >= 15) {
                rotation -= 15;
                increment++;
            }
            while (rotation <= -15) {
                rotation += 15;
                increment--;
            }
            const targetPos = dropArea.mapToItem(dropArea.target, event.x, event.y);
            let anchor = isGroupDialog
                ? dropArea.target.itemAt(targetPos.x, targetPos.y)
                : dropArea.target.childAt(targetPos.x, targetPos.y);
            if (!anchor && !isGroupDialog && dropArea.target.width > 0 && dropArea.target.height > 0) {
                const clampedX = Math.max(1, Math.min(dropArea.target.width - 1, targetPos.x));
                const clampedY = Math.max(1, Math.min(dropArea.target.height - 1, targetPos.y));
                if (tasks.vertical) {
                    if (targetPos.y >= 0 && targetPos.y <= dropArea.target.height) {
                        anchor = dropArea.target.childAt(clampedX, targetPos.y);
                    }
                } else {
                    if (targetPos.x >= 0 && targetPos.x <= dropArea.target.width) {
                        anchor = dropArea.target.childAt(targetPos.x, clampedY);
                    }
                }
            }
            if (anchor && !anchor.model) {
                anchor = null;
            }
            if (Plasmoid.configuration.wheelEnabled === 3) {
                const loudest = anchor?.audioStreams?.reduce((loudest, stream) => Math.max(loudest, stream.volume), 0)
                const step = (pulseAudio.item.normalVolume - pulseAudio.item.minimalVolume) * pulseAudio.item.globalConfig.volumeStep / 100;
                anchor?.audioStreams?.forEach((stream) => {
                    let delta = step * increment;
                    if (loudest > 0) {
                        delta *= stream.volume / loudest;
                    }
                    const volume = stream.volume + delta;
                    console.log(volume, Math.max(pulseAudio.item.minimalVolume, Math.min(volume, pulseAudio.item.normalVolume)));
                    stream.model.Volume = Math.max(pulseAudio.item.minimalVolume, Math.min(volume, pulseAudio.item.normalVolume));
                    stream.model.Muted = volume === 0
                })
            return;
            }
            while (increment !== 0) {
                TaskTools.activateNextPrevTask(anchor, increment < 0, Plasmoid.configuration.wheelSkipMinimized, Plasmoid.configuration.wheelEnabled, tasks);
                increment += (increment < 0) ? 1 : -1;
            }
        }
    }
}
