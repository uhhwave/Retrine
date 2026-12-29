// Search redesign: the Browse page's header the way Home has it (Redesigned/Home/HomeHeader.x). A large title at the
// leading edge in place of Spotify's small one; the avatar that opens the side drawer at the trailing edge; the camera
// that scans Spotify codes gone unless asked for (SGRKeySearchSpotifyCodes), when it stands beside the avatar on one
// glass capsule with it; and the scrim Spotify lays behind the header gone, the soft scroll edge (Kit/SGREdgeEffect.x)
// being what keeps the header clear of the cards scrolling under it. The page's layout pass also closes the gap the
// collapsed sections leave (SearchSections.x).
//
// Tree (trees/clean/search/01.txt:376-427): BrowsePageViewController's view holds the list (id=BrowsePage.ContentScrollView),
// a 402x216 UIView around Reprise_LiquidGlassKit LiquidGlass.GradientView (the scrim), and at {0, 62} the header's
// ElementView 402x124: a vertical UIStackView {16, 0} 370x108 of the toolbar row and the search field. The toolbar row
// is a UIStackView id=SearchToolBar.Header 370x48 of ListeningActivity_ElementsKit.AdaptiveFaceContainer {0, 7} 32x34
// (the avatar), SPTEncoreLabel id=SearchHeaderFind.HeaderLabel {40, 0} 278x48 ("Search", 21pt), the camera
// (id=SearchToolBar.AccessoryItem.ScannablesButton) and a hidden accessory button.
//
// Scrolled, Spotify slides the header up 56pt and fades the toolbar row out (03.txt:647-651, a=0.00), keeping the search
// field. So the title goes into that row as a subview the stack does not arrange: it slides and fades with the row, and
// its avatar moves to the trailing edge by the row's layout direction, as on Home. The title's text is Spotify's own
// label's, so it follows the app's language.
#import "Core/SGCore.h"
#import "Core/SGPageWash.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRFocus.h"
#import "Redesigned/Kit/SGRHeaderLayout.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Search.h"
#import "SearchGlowView.h"
#import "Redesigned/Kit/SGRPass.h"

// Layout passes without the header before that is logged.
static const NSUInteger kMissesLogged = 60;
static NSString *const kCameraIdentifier = @"SearchToolBar.AccessoryItem.ScannablesButton";
// The header's pill, sized as Home's and the Library's (HomeHeader.x): 44pt tall, the avatar's centre half that in
// from its end, the camera's 48pt before it, which is 32pt from the avatar's edge.
static const CGFloat kPillHeight = 44, kPillPad = 6, kPillFaceGap = 32;
// The capsule's material goes and comes back over this long as Spotify fades the row out and in.
static const NSTimeInterval kGlassFade = 0.15;

static char kTitleKey, kGroupKey, kGlowKey, kPushedChildKey;
static NSHashTable<SGRSearchGlowView *> *sg_browseGlows;

static __weak UICollectionView *sg_list;
static __weak UIStackView *sg_row;
static __weak UIView *sg_scrim;

// A depth first search that leaves the list out: the header and the scrim sit beside it, and its cells are hundreds of views.
static UIView *findOutsideList(UIView *view, NSString *identifier) {
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UICollectionView.class]) continue;
        if ([sub.accessibilityIdentifier isEqualToString:identifier]) return sub;
        UIView *found = findOutsideList(sub, identifier);
        if (found) return found;
    }
    return nil;
}

static void layoutBrowseGlow(UIView *view) {
    SGRSearchGlowView *glow = objc_getAssociatedObject(view, &kGlowKey);
    BOOL want = SGEnabled(SGRKeySearchGlow);
    if (!want) {
        if (glow) {
            [glow removeFromSuperview];
            objc_setAssociatedObject(view, &kGlowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!glow) {
        Class glowClass = NSClassFromString(@"SGRSearchGlowView");
        if (!glowClass) return;
        glow = [glowClass new];
        objc_setAssociatedObject(view, &kGlowKey, glow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [sg_browseGlows addObject:glow];
    }
    if (glow.superview != view) {
        NSUInteger idx = sg_list && sg_list.superview == view ? [view.subviews indexOfObjectIdenticalTo:sg_list] + 1 : 0;
        [view insertSubview:glow atIndex:MIN(idx, view.subviews.count)];
    }
    CGFloat height = view.safeAreaInsets.top + 180;
    CGRect frame = CGRectMake(0, 0, view.bounds.size.width, height);
    if (!CGRectEqualToRect(glow.frame, frame)) glow.frame = frame;
    [glow refreshAppearance];
}

static BOOL windowHasFirstResponder(UIView *root) {
    if (!root) return NO;
    return SGFirstView(root, ^BOOL(UIView *v) {
        return v.isFirstResponder;
    }) != nil;
}

static void activateSearchBarIfNeeded(UIViewController *controller) {
    if (!SGHidden(SGRKeySearchOpensKeyboard)) return;
    if (controller.presentedViewController || controller.navigationController.viewControllers.count > 1) return;
    UIView *view = controller.viewIfLoaded;
    if (!view.window || windowHasFirstResponder(view.window)) return;
    UIView *bar = findOutsideList(view, @"SearchHeaderFind.SearchBar");
    if (!bar) return;
    __weak UIView *weakBar = bar;
    __weak UIViewController *weakVC = controller;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *liveBar = weakBar;
        UIViewController *liveVC = weakVC;
        if (!liveBar.window || !liveVC || liveVC.presentedViewController || windowHasFirstResponder(liveBar.window)) return;
        UIView *input = SGFirstView(liveBar, ^BOOL(UIView *v) {
            return [v isKindOfClass:UITextField.class] || [v isKindOfClass:UITextView.class];
        });
        if (input && [input canBecomeFirstResponder]) [input becomeFirstResponder];
        else SGRActivate(liveBar);
    });
}

// The page's parts, found once per page: the page lays out on every step of its header sliding. A miss costs a walk of the
// header alone, so the page keeps looking while it loads.
static BOOL findParts(UIView *view) {
    if (sg_row && sg_list && [sg_row isDescendantOfView:view] && [sg_list isDescendantOfView:view]) return YES;
    sg_list = nil;
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UICollectionView.class] && [sub.accessibilityIdentifier isEqualToString:SGRSearchListIdentifier]) {
            sg_list = (UICollectionView *)sub;
        }
        UIView *scrim = SGRChildOfClass(sub, SGClassOnce(NSClassFromString(@"_TtCO22Reprise_LiquidGlassKit11LiquidGlass12GradientView")));
        if (scrim) sg_scrim = scrim;
    }
    UIView *row = findOutsideList(view, @"SearchToolBar.Header");
    sg_row = [row isKindOfClass:UIStackView.class] ? (UIStackView *)row : nil;
    if (sg_row && sg_list) return YES;
    static NSUInteger misses;
    if (++misses == kMissesLogged) {
        SGLog(@"redesign search: page parts not found in %lu passes (toolbar row %@, list %@), the header left as Spotify's",
              (unsigned long)misses, sg_row ? @"found" : @"missing", sg_list ? @"found" : @"missing");
    }
    return NO;
}

static NSString *titleText(UIStackView *row) {
    UIView *label = nil;
    for (UIView *part in row.arrangedSubviews) {
        if ([part.accessibilityIdentifier isEqualToString:@"SearchHeaderFind.HeaderLabel"]) label = part;
    }
    for (UIView *sub in label.subviews) {
        if ([sub isKindOfClass:UILabel.class] && ((UILabel *)sub).text.length) return ((UILabel *)sub).text;
    }
    return SGL(@"settings.search_tab.title", @"Search");
}

// The capsule's glass takes no alpha (SGRGlass.h), and Spotify fades the row it stands in as the page scrolls: its
// material goes once the row is half faded and comes back with it, on the page's passes, which follow every step.
static __weak UIView *sg_groupPane;
static BOOL sg_groupShown;

static void followFade(UIStackView *row, UIView *pane) {
    if (pane != sg_groupPane) {
        sg_groupPane = pane;
        sg_groupShown = YES;
    }
    BOOL shown = row.alpha > 0.5;
    if (!pane || shown == sg_groupShown) return;
    sg_groupShown = shown;
    [UIView animateWithDuration:kGlassFade animations:^{ SGRShowGlass(pane, shown); }];
}

// Spotify's camera, its action its own, beside the avatar: the row reversed for the avatar arranges it off its leading
// edge, so it is moved by a transform, which keeps its touches and outlives the stack's next pass. Whether it is there.
static BOOL placeCamera(UIView *camera, UIView *face, BOOL rtl) {
    if (!camera || !face || camera.hidden || !SGHidden(SGRKeySearchSpotifyCodes)) {
        SGRVanish(camera);
        if (camera && !CGAffineTransformIsIdentity(camera.transform)) camera.transform = CGAffineTransformIdentity;
        return NO;
    }
    CGFloat x = (rtl ? CGRectGetMaxX(face.frame) + kPillFaceGap : CGRectGetMinX(face.frame) - kPillFaceGap) - camera.bounds.size.width / 2;
    // The center is where the stack put it, whatever transform an earlier pass left on it.
    CGFloat natural = camera.center.x - camera.bounds.size.width / 2;
    CGAffineTransform move = CGAffineTransformMakeTranslation(x - natural, 0);
    if (!CGAffineTransformEqualToTransform(camera.transform, move)) camera.transform = move;
    if (camera.alpha != 1) camera.alpha = 1;
    camera.userInteractionEnabled = YES;
    camera.accessibilityElementsHidden = NO;
    return YES;
}

static void layoutHeader(UIStackView *row) {
    SGRVanish(sg_scrim);

    UIView *face = nil, *camera = nil;
    NSString *text = titleText(row);
    for (UIView *part in row.arrangedSubviews) {
        if (SGRIsAvatar(part) && !face) face = part;
        else if (!camera && [part.accessibilityIdentifier isEqualToString:kCameraIdentifier]) camera = part;
        else SGRVanish(part);
    }
    UIView *parent = row.superview;
    BOOL rtl = parent.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    UISemanticContentAttribute direction = rtl ? UISemanticContentAttributeForceLeftToRight : UISemanticContentAttributeForceRightToLeft;
    if (row.semanticContentAttribute != direction) {
        row.semanticContentAttribute = direction;
        [row setNeedsLayout];
    }
    BOOL codesEnabled = SGHidden(SGRKeySearchSpotifyCodes);
    NSDirectionalEdgeInsets margins = row.layoutMarginsRelativeArrangement ? row.directionalLayoutMargins : NSDirectionalEdgeInsetsZero;
    CGFloat inset = face && ((camera && codesEnabled) || SGBelowiOS26()) ? kPillPad : 0;
    if (face && margins.leading != inset) {
        margins.leading = inset;
        row.insetsLayoutMarginsFromSafeArea = NO;
        row.directionalLayoutMargins = margins;
        row.layoutMarginsRelativeArrangement = YES;
    }
    [row layoutIfNeeded];
    // The first pass can grow the toolbar from its fitting width to the page width.
    // Read its safe span and its bounds on the same side of that pass.
    // Reserve the avatar's usual side margin before intersecting with the toolbar:
    // a row flush with the safe edge still needs room for the glass around the face.
    CGRect safe = SGRHeaderBoundsWithMargin(row, SGRSideMargin);
    if (face) {
        CGFloat half = face.bounds.size.width / 2;
        CGFloat dx = rtl ? MAX(0, CGRectGetMinX(safe) + half - face.center.x)
                         : MIN(0, CGRectGetMaxX(safe) - half - face.center.x);
        CGAffineTransform move = face.transform;
        if (move.tx != dx) { move.tx = dx; face.transform = move; }
    }
    BOOL codes = placeCamera(camera, face, rtl);
    if (SGBelowiOS26() && face) {
        static char faceGlass;
        if (!codes) SGRGlassInside(face, &faceGlass, SGRGlassCircleSize);
        else {
            UIView *standalone = objc_getAssociatedObject(face, &faceGlass);
            if (standalone) {
                SGGlassDetachTouch(standalone);
                [standalone removeFromSuperview];
                objc_setAssociatedObject(face, &faceGlass, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
    CGFloat cameraPad = (kPillHeight - camera.bounds.size.width) / 2;
    UIView *pane = SGRGlassGroupPillEdges(row, codes ? @[camera, face] : @[], &kGroupKey, kPillHeight, rtl ? kPillPad : cameraPad, rtl ? cameraPad : kPillPad);
    followFade(row, pane);

    UILabel *title = SGRLargeTitleIn(row, &kTitleKey);
    if (![title.text isEqualToString:text]) {
        title.text = text;
        title.accessibilityLabel = text;
    }
    UIFont *font = SGCategoryCappedFont(SGRFocus() ? UIFontTextStyleTitle2 : UIFontTextStyleLargeTitle, UIFontWeightBold, UIContentSizeCategoryLarge);
    if (![title.font isEqual:font]) title.font = font;

    CGRect group = codes && pane ? pane.superview.frame : face.frame;
    CGFloat trailing = !face ? safe.size.width :
        (rtl ? CGRectGetMaxX(safe) - CGRectGetMaxX(group) : CGRectGetMinX(group) - CGRectGetMinX(safe)) - SGRGrid;
    CGFloat height = ceil(font.lineHeight);
    CGFloat width = MAX(0, trailing);
    CGRect frame = CGRectMake(SGRHeaderX(safe, rtl, 0, width), round(CGRectGetMidY(row.bounds) - height / 2), width, height);
    if (!CGRectEqualToRect(title.frame, frame)) title.frame = frame;

    static BOOL logged;
    if (!logged && row.window && CGRectGetMinX(row.frame) >= 0 && row.bounds.size.width > 0) {
        logged = YES;
        SGLog(@"redesign search: toolbar row %@, avatar %@, title %@ \"%@\", scrim %@", NSStringFromCGRect(row.frame),
              face ? NSStringFromCGRect(face.frame) : @"not found", NSStringFromCGRect(frame), text, sg_scrim ? @"found" : @"not found");
    }
}

%hook _TtC21Browse_BrowsePageImpl24BrowsePageViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    BOOL returnedFromChild = [objc_getAssociatedObject(self, &kPushedChildKey) boolValue];
    objc_setAssociatedObject(self, &kPushedChildKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!returnedFromChild) activateSearchBarIfNeeded((UIViewController *)self);
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    UIViewController *vc = (UIViewController *)self;
    BOOL pushedChild = vc.navigationController && vc.navigationController.viewControllers.count > 1 &&
                       vc.navigationController.topViewController != vc;
    objc_setAssociatedObject(self, &kPushedChildKey, pushedChild ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    if (!view) return;
    BOOL ready = findParts(view);
    if (SGRThemeStyle) {
        UIColor *canvas = SGRThemeForPage(nil).canvas;
        SGRThemeStyle(view, nil, canvas);
        SGRThemeStyle(sg_list, nil, canvas);
    }
    if (!ready) return;
    layoutBrowseGlow(view);
    layoutHeader(sg_row);
    if (SGBelowiOS26()) {
        UIView *block = sg_row;
        while (block && block.superview != view) block = block.superview;
        if (block != sg_row) SGRHoldClear(block);
        for (UIView *sub in view.subviews) {
            if ([sub isMemberOfClass:UIView.class] && !sub.subviews.count && CGRectGetMinY(sub.frame) == 0 &&
                sub.bounds.size.width == view.bounds.size.width && sub.bounds.size.height <= view.safeAreaInsets.top)
                SGRHoldClear(sub);
        }
    }
    SGRSearchCloseGap(sg_list);
    SGApplyPageWash(sg_list, sg_row);
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    %orig;
    [((UIViewController *)self).viewIfLoaded setNeedsLayout];
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_browseGlows = [NSHashTable weakObjectsHashTable];
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGPrefsChanged();
            for (SGRSearchGlowView *glow in sg_browseGlows.allObjects) [glow refreshAppearance];
            [sg_row.superview.superview setNeedsLayout];
        });
    }];
    %init;
    SGRequireClasses(@[
        @"_TtC21Browse_BrowsePageImpl24BrowsePageViewController",
        @"_TtC29ListeningActivity_ElementsKit21AdaptiveFaceContainer",
    ]);
}
