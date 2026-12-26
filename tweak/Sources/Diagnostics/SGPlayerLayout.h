#import <UIKit/UIKit.h>

typedef NS_ENUM(unsigned, SGLayoutSource) {
    SGLayoutPlayer, SGLayoutInformation, SGLayoutContainer, SGLayoutTitleKVO, SGLayoutBoundsKVO,
    SGLayoutPositionKVO, SGLayoutTitleSwap, SGLayoutPlaceRow, SGLayoutWiden, SGLayoutMenu,
    SGLayoutMenuNotification, SGLayoutLineObserver, SGLayoutFooter, SGLayoutMargin,
    SGLayoutPin, SGLayoutSpacing, SGLayoutTrailing, SGLayoutTrackSwap, SGLayoutFloatingKVO, SGLayoutSourceCount
};

typedef struct {
    int style, background, font;
    BOOL redesign, theme, line, star, columns, page, contrast, simplified;
} SGLayoutLook;

typedef struct {
    __unsafe_unretained UIView *row, *container, *more, *add, *ban, *video, *dj, *next;
    CGFloat before, after, inset;
    BOOL changed, created, moved, posted;
} SGLayoutDetail;

void SGLayoutRecord(SGLayoutSource source, SGLayoutDetail detail);
void SGLayoutSetLookProvider(SGLayoutLook (*provider)(void));
void SGLayoutWatch(UIView *row, UILabel *title, UILabel *artist);
BOOL SGLayoutEnter(SGLayoutSource source, UIView *view);
void SGLayoutLeave(BOOL *entered);
#define SGLayoutScope(source, view) \
    BOOL sgLayoutScope __attribute__((cleanup(SGLayoutLeave))) = SGLayoutEnter(source, view)

NSString *SGPlayerLayoutDiagnostics(void);
NSString *SGPlayerLayoutLastChurn(void);
