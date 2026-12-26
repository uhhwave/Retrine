#include <stdbool.h>
#include <math.h>

static inline double SGRLinearChannel(long channel) {
    double value = (channel & 0xFF) / 255.0;
    return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4);
}

static inline double SGRLuminance(long rgb) {
    return 0.2126 * SGRLinearChannel(rgb >> 16) + 0.7152 * SGRLinearChannel(rgb >> 8) + 0.0722 * SGRLinearChannel(rgb);
}

static inline bool SGRBlackReadsBetter(long rgb) {
    // Black reads worst inside the selected bubble (~60% of the bar's luminance), white outside it.
    double bar = SGRLuminance(rgb);
    return (0.6 * bar + 0.05) / 0.05 >= 1.05 / (bar + 0.05);
}
