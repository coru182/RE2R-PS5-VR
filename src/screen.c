// SPDX-License-Identifier: GPL-3.0-or-later
/* A flat screen that hangs in the room. Each eye gets the whole picture, with the edges where that eye
 * sees them: that puts it at its distance, and it stays there when the head moves. */
#include "module.h"

#define DISTANCE 3.0f
#define WIDTH 4.2f
#define FOLLOW 0.17f /* cosine of 80 degrees: beyond it the back of the picture would come into view */
#define ROOM 1.2f    /* metres the head can move from where it was */

static Vec centre, seat;
static Quat turn = {0, 0, 0, 1};

void screen_place(const Pose *head, float slack) {
    const Vec ahead = turned(head->turn, (Vec){0, 0, -1}), up = turned(head->turn, (Vec){0, 1, 0});
    const float flat = root(ahead.x * ahead.x + ahead.z * ahead.z);
    /* looking at the floor or the ceiling, the top of the head tells where the front is */
    const Vec front = flat > 0.3f ? ahead : scale(up, ahead.y < 0 ? 1 : -1);
    const float pitch = angle(ahead.y, flat);
    turn = facing(angle(-front.x, -front.z), pitch > slack ? pitch - slack : pitch < -slack ? pitch + slack : 0);
    seat = head->pos;
    centre = add(seat, turned(turn, (Vec){0, 0, -DISTANCE}));
}

bool screen_lost(const Pose *head) {
    const Vec moved = sub(head->pos, seat), ahead = turned(head->turn, (Vec){0, 0, -1});
    return dot(moved, moved) > ROOM * ROOM || dot(ahead, turned(turn, (Vec){0, 0, -1})) < FOLLOW;
}

void screen_view(View *v, const Pose *head) {
    const float w = WIDTH / 2, h = w * (float)picture_h / (float)picture_w;
    v->tex_w = v->w = picture_w;
    v->tex_h = picture_h;
    v->turn = turn;
    v->pos = head->pos;
    for (int eye = 0; eye < 2; eye++) {
        const Vec side = turned(head->turn, (Vec){(eye ? 0.5f : -0.5f) * eye_gap, 0, 0});
        const Vec at = turned(inverse(turn), sub(add(head->pos, side), centre)); /* the eye, seen from the screen */
        v->x[eye] = 0;
        v->edges[eye][0] = (w + at.x) / at.z;
        v->edges[eye][1] = (w - at.x) / at.z;
        v->edges[eye][2] = (h - at.y) / at.z;
        v->edges[eye][3] = (h + at.y) / at.z;
    }
}
