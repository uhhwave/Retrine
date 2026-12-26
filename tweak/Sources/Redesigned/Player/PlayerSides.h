#pragma once
#include <math.h>
#include <stdbool.h>

enum {
    SGRSideHead = 40, SGRSideBar = 85, SGRSidePlay = 146, SGRSidePlayAlone = 166,
    SGRSideVolume = 197, SGRSideFoot = 247, SGRSideRows = 292
};

typedef struct {
    bool two;
    double column, cover, coverTop;
    double lines, linesWidth;
} SGRPlayerSides;

static inline SGRPlayerSides SGRPlayerSidesFor(double width, double height, double safeTop, double safeLeft, double safeRight,
                                              double foldFrom, double foldTo) {
    SGRPlayerSides sides = {0};
    double room = width - safeLeft - safeRight;
    if (room < 700 || width <= height || height < 600) return sides;
    bool folds = foldTo > foldFrom;
    double middle = safeLeft + round(room / 2), margin = room < 900 ? 24 : 48;
    double left = safeLeft + margin, right = (folds ? foldFrom : middle) - margin;
    double top = fmax(24, safeTop), available = height - top - SGRSideRows;
    sides.cover = floor(fmin(fmin(500, right - left), available));
    sides.column = round((left + right - sides.cover) / 2);
    sides.coverTop = top + round((available - sides.cover) / 2);
    sides.lines = (folds ? foldTo : middle) + (folds ? 24 : margin / 2);
    sides.linesWidth = fmin(640, width - safeRight - (sides.column - safeLeft) - sides.lines);
    sides.two = sides.cover >= 280 && sides.linesWidth >= 290;
    return sides;
}
