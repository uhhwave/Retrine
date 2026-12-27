#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Playlist/Playlist.h"
#import "Album.h"

static const CGFloat kTextGap = 12;
// What the dots of ⋯ stop short of the page margin by.
static const CGFloat kMoreShift = 7;
static char kArtKey, kMoreKey, kLeadKey, kImportKey, kImportGlassKey;

void SGRAlbumMove(UIView *view, CGFloat x, CGFloat y) {
    CGAffineTransform to = CGAffineTransformMakeTranslation(x, y);
    if (!CGAffineTransformEqualToTransform(view.transform, to)) view.transform = to;
}

// Where Spotify laid the view in its superview, whatever this has moved it by.
static CGRect placeOf(UIView *view) {
    CGSize size = view.bounds.size;
    return CGRectMake(view.center.x - size.width / 2, view.center.y - size.height / 2, size.width, size.height);
}

static CGFloat leadOf(UIView *artists, BOOL rtl) {
    UIView *stack = artists.superview;
    if (!stack) return 0;
    CGRect place = placeOf(artists);
    return MAX(0, rtl ? stack.bounds.size.width - CGRectGetMaxX(place) : place.origin.x);
}

static UIView *childHolding(UIView *ancestor, UIView *view) {
    while (view && view.superview != ancestor) view = view.superview;
    return view;
}

// The badges to the front of the line, and what was before them over by the room they took. The artists stay.
static void orderLine(UIView *line, UIView *artists, BOOL rtl) {
    UIView *holder = childHolding(line, artists);
    if (!holder) return;
    CGFloat lead = holder.hidden || artists.hidden ? 0 : leadOf(artists, rtl);
    CGRect place = placeOf(holder);
    CGFloat before = rtl ? line.bounds.size.width - CGRectGetMaxX(place) : place.origin.x;
    CGFloat sign = rtl ? -1 : 1;
    for (UIView *v in line.subviews) {
        if (v == holder) continue;
        BOOL first = rtl ? v.center.x > CGRectGetMaxX(place) : v.center.x < place.origin.x;
        SGRAlbumMove(v, first ? sign * lead : 0, 0);
    }
    for (UIView *v in artists.superview.subviews) {
        if (v != artists) SGRAlbumMove(v, lead > 0 ? -sign * before : 0, 0);
    }
}

static void closeGap(UIView *row, UIView *title, UIView *line, UIView *artists) {
    UIView *column = title.superview;
    UIView *holder = childHolding(line, artists);
    CGFloat text = 0;
    for (UIView *v in line.subviews) {
        if (!v.hidden) text = MAX(text, v.bounds.size.height);
        // The filler after the artists is as tall as the line, taller than its text.
        if (v == holder) break;
    }
    if (line.hidden || text <= 0) {
        SGRAlbumMove(title, 0, 0);
        SGRAlbumMove(line, 0, 0);
        return;
    }
    CGFloat height = title.bounds.size.height, scale = MAX(1, row.traitCollection.displayScale);
    CGFloat middle = [row convertPoint:CGPointMake(0, CGRectGetMidY(row.bounds)) toView:column].y;
    CGFloat top = round((middle - (height + text) / 2) * scale) / scale;
    SGRAlbumMove(title, 0, top + height / 2 - title.center.y);
    SGRAlbumMove(line, 0, top + height + text / 2 - line.center.y);
}

CGFloat SGRAlbumPlaceLocalRow(UIView *row, UIView *title, UIView *artists) {
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    UIView *line = title ? childHolding(title.superview, artists) : nil;
    if (line && line != title) {
        orderLine(line, artists, rtl);
        closeGap(row, title, line, artists);
        objc_setAssociatedObject(artists, &kLeadKey, @(leadOf(artists, rtl)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else {
        for (UIView *v in title.superview.subviews) SGRAlbumMove(v, 0, 0);
    }
    // The button's own transform is Spotify's to animate a press with.
    UIView *more = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", &kMoreKey).superview;
    if (more) SGRAlbumMove(more, rtl ? -kMoreShift : kMoreShift, 0);
    UIView *art = SGRFindByIdentifier(row, @"Encore.ImageView", &kArtKey);
    if (!art) return 0;
    if (art.layer.cornerRadius != SGRRadiusThumb) {
        art.layer.cornerRadius = SGRRadiusThumb;
        art.layer.cornerCurve = kCACornerCurveContinuous;
        art.clipsToBounds = YES;
    }
    return art.bounds.size.width + kTextGap;
}

BOOL SGRAlbumLocalLineChanged(UIView *artists) {
    NSNumber *was = objc_getAssociatedObject(artists, &kLeadKey);
    if (!was) return NO;
    [artists.superview layoutIfNeeded];
    BOOL rtl = artists.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    return fabs(was.doubleValue - leadOf(artists, rtl)) > 0.1;
}

// The Import row has no identifier but its word, in Spotify's language.
BOOL SGRAlbumGlassImport(UICollectionViewCell *cell) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = !SGBelowiOS26() && SGEnabled(SGRKeyGlassAddButtons); });
    if (!on) return NO;
    [cell.contentView layoutIfNeeded];
    UIView *box = SGFindRemembered(cell, &kImportKey, ^BOOL(UIView *v) {
        if (objc_getAssociatedObject(v, &kImportGlassKey)) return YES;
        return [v isMemberOfClass:UIView.class] && fabs(v.bounds.size.width - 48) < 2 && fabs(v.bounds.size.height - 48) < 2
            && v.backgroundColor && SGClassNamed(v.subviews.firstObject.class, @"IconView");
    });
    if (box) SGRGlassAddBox(box, &kImportGlassKey, SGRRadiusThumb);
    return YES;
}
