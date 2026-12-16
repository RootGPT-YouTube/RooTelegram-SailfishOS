/*
    This file is part of RooTelegram.

    RooTelegram is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    RooTelegram is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with RooTelegram. If not, see <http://www.gnu.org/licenses/>.
*/

#include "longpressarea.h"

#include <QGuiApplication>
#include <QMouseEvent>
#include <QQuickWindow>
#include <QStyleHints>

LongPressArea::LongPressArea(QQuickItem *parent) : QQuickItem(parent), active(true)
{
    setFiltersChildMouseEvents(true);
    timer.setSingleShot(true);
    connect(&timer, SIGNAL(timeout()), this, SLOT(handleTimeout()));
}

bool LongPressArea::childMouseEventFilter(QQuickItem *, QEvent *event)
{
    switch (event->type()) {
    case QEvent::MouseButtonPress:
        if (active) {
            pressPosition = static_cast<QMouseEvent *>(event)->windowPos();
            timer.start(QGuiApplication::styleHints()->mousePressAndHoldInterval());
        }
        break;
    case QEvent::MouseMove:
        if (timer.isActive()
                && (static_cast<QMouseEvent *>(event)->windowPos() - pressPosition).manhattanLength()
                    > QGuiApplication::styleHints()->startDragDistance()) {
            timer.stop();
        }
        break;
    case QEvent::MouseButtonRelease:
    case QEvent::UngrabMouse:
        timer.stop();
        break;
    default:
        break;
    }
    return false;
}

void LongPressArea::handleTimeout()
{
    if (!active || !window()) {
        return;
    }
    QQuickItem *item = window()->mouseGrabberItem();
    while (item && item != this) {
        // Sul cursore di audio e video il dito fermo sta cercando un punto, non il menu.
        if (item->property("sliderValue").isValid()) {
            return;
        }
        item = item->parentItem();
    }
    // Il dito deve essere ancora di un figlio: se il tocco e' passato al ListItem
    // (pressAndHold suo) o alla lista che scorre, da qui non si vede il rilascio.
    if (!item || window()->mouseGrabberItem() == this) {
        return;
    }
    // Il resto del gesto e' nostro: il figlio riceve canceled e al rilascio non scatta.
    grabMouse();
    setKeepMouseGrab(true);
    emit longPressed();
}

void LongPressArea::mouseMoveEvent(QMouseEvent *event)
{
    event->accept();
}

void LongPressArea::mouseReleaseEvent(QMouseEvent *event)
{
    setKeepMouseGrab(false);
    event->accept();
}

void LongPressArea::mouseUngrabEvent()
{
    setKeepMouseGrab(false);
}
