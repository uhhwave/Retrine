#include <stdio.h>
#include "TabBarInk.h"

int main(void) {
    double worst = 21;
    for (long rgb = 0; rgb <= 0xFFFFFF; rgb++) {
        double bar = SGRLuminance(rgb);
        double contrast = SGRBlackReadsBetter(rgb) ? (0.6 * bar + 0.05) / 0.05 : 1.05 / (bar + 0.05);
        if (contrast < worst) worst = contrast;
    }
    printf("Lowest tab contrast %.2f:1\n", worst);
    return worst >= 3.7 && SGRBlackReadsBetter(0xFFFFFF) && !SGRBlackReadsBetter(0) && !SGRBlackReadsBetter(0xFA2D48) ? 0 : 1;
}
