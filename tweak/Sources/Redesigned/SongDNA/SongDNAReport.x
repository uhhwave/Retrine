#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRSurface.h"

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) return;
    for (NSString *name in @[@"SongDNA_ReportPageImpl.DataSourcesCardView",
                              @"SongDNAPages_ReportPageImpl.DataSourcesCardView"])
        SGRPassView(NSClassFromString(name), ^(UIView *v) {
            if ([v.accessibilityIdentifier isEqual:@"song-dna-report-data-sources-card"]) SGRSurfaceIn(v, 8);
        });
}
