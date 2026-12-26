#include <assert.h>
#include <stdio.h>
#include "PlayerSides.h"

static SGRPlayerSides fits(double width, double height, double top, double left, double right, double from, double to) {
    SGRPlayerSides s = SGRPlayerSidesFor(width, height, top, left, right, from, to);
    assert(s.two);
    double middle = to > from ? from : left + round((width - left - right) / 2);
    assert(s.column >= left + 20 && s.column + s.cover <= middle - 20);
    assert(s.cover >= 280 && s.cover <= 500);
    assert(s.coverTop >= top && s.coverTop + s.cover + SGRSideRows <= height);
    assert(s.lines >= (to > from ? to : middle) && s.linesWidth >= 290 && s.lines + s.linesWidth <= width - right);
    return s;
}

int main(void) {
    SGRPlayerSides duo = fits(951, 669, 0, 0, 84, 455.5, 495.5);
    assert(duo.cover >= 340);
    fits(951, 669, 0, 84, 0, 455.5, 495.5);
    fits(951, 669, 0, 0, 84, 0, 0);
    fits(1133, 744, 24, 0, 0, 0, 0);
    fits(1210, 834, 24, 0, 0, 0, 0);
    assert(fits(1376, 1032, 24, 0, 0, 0, 0).cover == 500);
    assert(!SGRPlayerSidesFor(744, 1133, 24, 0, 0, 0, 0).two);
    assert(!SGRPlayerSidesFor(669, 951, 82, 0, 0, 0, 0).two);
    assert(!SGRPlayerSidesFor(678, 466, 0, 84, 0, 0, 0).two);
    assert(!SGRPlayerSidesFor(956, 440, 0, 62, 62, 0, 0).two);
    assert(!SGRPlayerSidesFor(561, 744, 24, 0, 0, 0, 0).two);
    puts("player sides: passed");
    return 0;
}
