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

#ifndef LONGPRESSAREA_H
#define LONGPRESSAREA_H

#include <QPointF>
#include <QQuickItem>
#include <QTimer>

// Riconosce la pressione prolungata su tutto cio' che contiene, anche dove un figlio
// (GIF, video, pulsante, link) si prende il dito con la sua MouseArea: i MouseArea che non
// gestiscono pressAndHold la ignorano e il menu del messaggio non si apriva.
// Tocchi brevi e trascinamenti arrivano ai figli come se l'area non ci fosse.
// Con enabled non si puo' spegnere (disabiliterebbe i figli): c'e' active.
class LongPressArea : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(bool active MEMBER active NOTIFY activeChanged)

public:
    explicit LongPressArea(QQuickItem *parent = Q_NULLPTR);

signals:
    void activeChanged();
    void longPressed();

protected:
    bool childMouseEventFilter(QQuickItem *item, QEvent *event) Q_DECL_OVERRIDE;
    void mouseMoveEvent(QMouseEvent *event) Q_DECL_OVERRIDE;
    void mouseReleaseEvent(QMouseEvent *event) Q_DECL_OVERRIDE;
    void mouseUngrabEvent() Q_DECL_OVERRIDE;

private slots:
    void handleTimeout();

private:
    QTimer timer;
    QPointF pressPosition;
    bool active;
};

#endif // LONGPRESSAREA_H
