#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "ArtistLogoBinding.h"
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/SGArtistLogoMedia.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Redesigned/ArtworkStudio/SGRArtworkStudio.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRLogoMotion.h"
#import "Redesigned/Kit/SGRLogoTrim.h"
#import "Redesigned/Album/Album.h"
#import "Artist.h"
#import "ArtistLogoEffect.h"

static NSString *chooseTitle(void) { return SGL(@"settings.artist.logo.choose", @"Choose Logo"); }
static NSString *automaticTitle(void) { return SGL(@"settings.artist.logo.automatic", @"Use Automatic"); }
static NSString *editTitle(void) { return SGL(@"settings.artist.logo.edit", @"Edit Logo"); }
static NSString *writeProblem(void) {
    return SGL(@"settings.artist.logo.write_error", @"Couldn’t update the saved logo choice. Check your storage and try again.");
}
static NSString *imageProblem(void) {
    return SGL(@"settings.artist.logo.image_error", @"Couldn’t open this image. Try again or choose another image.");
}
static NSString *staleProblem(void) {
    return SGL(@"settings.artist.logo.stale", @"The saved choice has changed. Close this sheet and choose again.");
}
static SGArtistLogoAdjustments defaultDraft(void) { return (SGArtistLogoAdjustments){NO, 1, 0, SGArtistLogoTintOriginal}; }

@interface SGRLogoStage : UIView
@property (nonatomic, weak) UIView *anchor;
@property (nonatomic, strong) SGRHeaderInfo *preview;
@property (nonatomic, strong) NSLayoutConstraint *stageHeight;
@end
@implementation SGRLogoStage
static const CGFloat minimumStageHeight = 104;
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _stageHeight = [self.heightAnchor constraintEqualToConstant:minimumStageHeight];
    _stageHeight.active = YES;
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.anchor.bounds.size.width;
    if (width <= 0 || self.bounds.size.width <= 0) return;
    CGFloat factor = MIN(1, self.bounds.size.width / width);
    CGFloat wanted = MAX(minimumStageHeight, ceil((2*self.preview.pinnedTop + [self.preview titleHeightForWidth:width]) * factor));
    if (_stageHeight.constant != wanted) _stageHeight.constant = wanted;
    CGFloat height = self.preview.pinnedTop + [self.preview contentHeightForWidth:width];
    self.preview.bounds = CGRectMake(0, 0, width, height);
    self.preview.transform = CGAffineTransformMakeScale(factor, factor);
    self.preview.center = CGPointMake(CGRectGetMidX(self.bounds), height * factor / 2);
}
@end

// One effect drawn still over the logo being edited, as the header fits it, on the page's own field.
@interface SGRLogoShaderThumb : UIView
@property (nonatomic, readonly) SGRLogoEffectView *effectView;
@property (nonatomic, readonly) UIImageView *plain;
@property (nonatomic, strong) UIImage *image;
@end
@implementation SGRLogoShaderThumb
static const CGFloat kThumbWidth = 96, kThumbHeight = 40, kThumbInset = 6;
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.layer.cornerRadius = 10;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    _plain = [UIImageView new];
    _plain.contentMode = UIViewContentModeScaleAspectFit;
    _plain.tintColor = UIColor.whiteColor;
    [self addSubview:_plain];
    _effectView = [SGRLogoEffectView new];
    _effectView.shown = YES;
    __weak SGRLogoShaderThumb *weakSelf = self;
    _effectView.drawn = ^{
        SGRLogoShaderThumb *thumb = weakSelf;
        if (thumb) thumb->_plain.hidden = thumb->_effectView.effect != SGRLogoEffectOff;
    };
    [self addSubview:_effectView];
    [NSLayoutConstraint activateConstraints:@[[self.widthAnchor constraintEqualToConstant:kThumbWidth],
                                              [self.heightAnchor constraintEqualToConstant:kThumbHeight]]];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    SGRLogoEffect effect = _effectView.effect;
    CGFloat margin = SGRLogoEffectMargin(effect);
    CGRect room = CGRectInset(self.bounds, kThumbInset, kThumbInset);
    _plain.frame = room;
    _plain.image = _image;
    _effectView.frame = CGRectInset(room, -margin, -margin);
    CGSize size = _image.size;
    BOOL off = effect == SGRLogoEffectOff || size.width <= 0 || size.height <= 0;
    _effectView.hidden = off;
    if (off) {
        _plain.hidden = NO;
        [_effectView showImage:nil frame:CGRectZero room:CGRectZero ink:nil paper:NO];
        return;
    }
    CGRect inner = CGRectInset(_effectView.bounds, margin, margin);
    CGFloat fit = MIN(inner.size.width / size.width, inner.size.height / size.height);
    CGRect frame = CGRectMake(CGRectGetMidX(inner) - size.width * fit / 2, CGRectGetMidY(inner) - size.height * fit / 2, size.width * fit, size.height * fit);
    UIColor *ink = _image.renderingMode == UIImageRenderingModeAlwaysTemplate ? _plain.tintColor : nil;
    [_effectView showImage:_image frame:frame room:inner ink:ink paper:NO];
}
@end

// Every logo effect over the logo being edited, found by name, and whether its light follows the tilt.
@interface SGRLogoShaderPicker : UITableViewController <UISearchResultsUpdating>
@property (nonatomic, strong) UIImage *sample;
@property (nonatomic, strong) UIColor *field;
@property (nonatomic) SGRLogoEffect chosen;
@property (nonatomic, copy) void (^picked)(SGRLogoEffect effect);
@end
@implementation SGRLogoShaderPicker {
    NSArray<NSString *> *_names;
    NSArray<NSNumber *> *_shown;
}
static NSString *const kShaderCell = @"shader", *const kTiltCell = @"tilt";
static const NSInteger kThumbTag = 1, kNameTag = 2;
- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.title = SGL(@"studio.logo.shader", @"Logo shader");
    _names = SGRLogoEffectNames();
    [self filter:nil];
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:kShaderCell];
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:kTiltCell];
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = SGL(@"studio.logo.shader.search", @"Search shaders");
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"common.done", @"Done")
        style:UIBarButtonItemStyleDone target:self action:@selector(done)];
}
- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)filter:(NSString *)text {
    NSMutableArray<NSNumber *> *shown = [NSMutableArray array];
    [_names enumerateObjectsUsingBlock:^(NSString *name, NSUInteger i, BOOL *stop) {
        if (!text.length || [name localizedStandardContainsString:text]) [shown addObject:@(i)];
    }];
    _shown = shown;
}
- (void)updateSearchResultsForSearchController:(UISearchController *)search {
    [self filter:[search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]];
    [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? _shown.count : 1;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 1) {
        UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:kTiltCell forIndexPath:path];
        UIListContentConfiguration *content = cell.defaultContentConfiguration;
        content.text = SGL(@"settings.artist.logo_tilt.title", @"Reacts to tilt");
        content.secondaryText = SGL(@"settings.artist.logo_tilt.subtitle", @"The logo effect’s light moves as you tilt the phone");
        cell.contentConfiguration = content;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISwitch *toggle = [UISwitch new];
        toggle.on = SGEnabled(SGRKeyArtistLogoTilt);
        toggle.accessibilityLabel = content.text;
        [toggle addTarget:self action:@selector(tilt:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        return cell;
    }
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:kShaderCell forIndexPath:path];
    SGRLogoEffect effect = (SGRLogoEffect)_shown[path.row].integerValue;
    SGRLogoShaderThumb *thumb = [cell.contentView viewWithTag:kThumbTag];
    UILabel *name = [cell.contentView viewWithTag:kNameTag];
    if (!thumb) {
        thumb = [SGRLogoShaderThumb new];
        thumb.tag = kThumbTag;
        name = [UILabel new];
        name.tag = kNameTag;
        name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        name.adjustsFontForContentSizeCategory = YES;
        name.numberOfLines = 0;
        for (UIView *view in @[thumb, name]) {
            view.translatesAutoresizingMaskIntoConstraints = NO;
            [cell.contentView addSubview:view];
        }
        UILayoutGuide *margins = cell.contentView.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[
            [thumb.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
            [thumb.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
            [thumb.topAnchor constraintGreaterThanOrEqualToAnchor:margins.topAnchor],
            [name.leadingAnchor constraintEqualToAnchor:thumb.trailingAnchor constant:14],
            [name.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
            [name.topAnchor constraintGreaterThanOrEqualToAnchor:margins.topAnchor],
            [name.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
        ]];
    }
    thumb.backgroundColor = self.field ?: UIColor.blackColor;
    thumb.image = self.sample;
    thumb.effectView.effect = effect;
    [thumb setNeedsLayout];
    name.text = _names[effect];
    cell.accessoryType = effect == self.chosen ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityLabel = name.text;
    cell.accessibilityTraits = effect == self.chosen ? UIAccessibilityTraitSelected : UIAccessibilityTraitNone;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section != 0) return;
    self.chosen = (SGRLogoEffect)_shown[path.row].integerValue;
    if (self.picked) self.picked(self.chosen);
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)tilt:(UISwitch *)toggle {
    SGSetEnabled(SGRKeyArtistLogoTilt, toggle.on);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
    if (self.picked) self.picked(self.chosen);
}
@end

@interface SGRArtistLogoSheet : UIViewController <PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate>
@property (nonatomic, strong) SGArtistLogoEdit *edit;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *albumURI, *albumTitle, *logoRevision;
@property (nonatomic, strong) NSNumber *coverGeneration;
@property (nonatomic) SGArtworkKind initialKind;
@property (nonatomic, strong) UIColor *field;
@property (nonatomic, weak) UIView *anchor;
@property (nonatomic, copy) BOOL (^current)(void);
@end

@implementation SGRArtistLogoSheet {
    UIStackView *_stack;
    NSProgress *_work, *_provider;
    NSURL *_file;
    UIImage *_image, *_foreground;
    CGRect _ink, _foregroundInk;
    NSProgress *_selection;
    SGArtistLogoAdjustments _draft;
    SGRHeaderInfo *_preview;
    SGRLogoLook *_look;
    SGRLogoTrimView *_crop;
    UIColorWell *_color;
    UISlider *_size, *_place;
    BOOL _savedLook, _transparent;
    UISlider *_scale, *_offset;
    UISlider *_x, *_y;
    UIButton *_effect;
    UIButton *_shader;
    SGArtworkDesign _design;
    UIImageView *_coverPreview;
    NSData *_albumPNG;
    BOOL _editingCover;
    UISwitch *_trim, *_removeBackground;
    UISegmentedControl *_tint;
    BOOL _submitting;
    id _observer;
}

- (void)discard {
    if (_preview) SGRStopLogo(_preview);
    _look = nil;
    [_selection cancel];
    [_work cancel];
    [_provider cancel];
    if (_file) [NSFileManager.defaultManager removeItemAtURL:_file error:nil];
    _file = nil;
}
- (void)dealloc {
    if (_observer) [NSNotificationCenter.defaultCenter removeObserver:_observer];
    [self discard];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentation { [self discard]; }
- (void)close { [self discard]; [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    if (@available(iOS 26, *)) self.view.backgroundColor = UIColor.clearColor;
    else self.view.backgroundColor = UIColor.systemBackgroundColor;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    _stack = [UIStackView new];
    _stack.axis = UILayoutConstraintAxisVertical;
    _stack.spacing = 12;
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:_stack];
    UILayoutGuide *content = scroll.contentLayoutGuide, *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor], [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor], [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [_stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:16], [_stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-16],
        [_stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16], [_stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [_stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]
    ]];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"common.cancel", @"Cancel")
        style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    [self menu];
    __weak typeof(self) weak = self;
    _observer = [NSNotificationCenter.defaultCenter addObserverForName:SGArtistLogosDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        dispatch_block_t update = ^{
            SGRArtistLogoSheet *sheet = weak;
            if (sheet && !sheet->_submitting && (!note.object || [note.object isEqual:sheet.edit.artistURI]) && sheet.edit.superseded) {
                sheet.navigationItem.prompt = staleProblem();
                if (sheet->_preview) sheet->_stack.userInteractionEnabled = NO;
            }
        };
        if (NSThread.isMainThread) update(); else dispatch_async(dispatch_get_main_queue(), update);
    }];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    SGArtworkKind kind = self.initialKind;
    self.initialKind = SGArtworkAll;
    if (kind == SGArtworkCover) [self editCover];
    else if (kind) [self editSaved];
}

- (UILabel *)label:(NSString *)text {
    UILabel *view = [UILabel new];
    view.text = text;
    view.numberOfLines = 0;
    view.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    view.adjustsFontForContentSizeCategory = YES;
    [_stack addArrangedSubview:view];
    return view;
}
- (UIButton *)button:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
    UIButtonConfiguration *config = UIButtonConfiguration.tintedButtonConfiguration;
    config.title = title;
    config.image = [UIImage systemImageNamed:symbol];
    config.imagePadding = 8;
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [_stack addArrangedSubview:button];
    return button;
}
- (void)page:(NSString *)title {
    self.title = title;
    self.navigationItem.rightBarButtonItem = nil;
    for (UIView *v in _stack.arrangedSubviews) [v removeFromSuperview];
    _preview = nil;
    [self label:self.albumTitle ?: self.artist].accessibilityTraits |= UIAccessibilityTraitHeader;
}
- (void)menu {
    if (self.albumURI) {
        [self page:SGL(@"studio.title", @"Cover & Logo Studio")];
        if (self.coverGeneration) [self button:SGL(@"studio.edit_cover", @"Edit Cover") symbol:@"photo" action:@selector(editCover)];
        [self label:SGL(@"studio.album_logo", @"Album logo")].accessibilityTraits |= UIAccessibilityTraitHeader;
        if (self.logoRevision) [self button:editTitle() symbol:@"slider.horizontal.3" action:@selector(editSaved)];
    } else {
    [self page:chooseTitle()];
    if (_edit.revisionID) [self button:editTitle() symbol:@"slider.horizontal.3" action:@selector(editSaved)];
    }
    [self button:SGL(@"settings.artist.logo.photos", @"Choose from Photos") symbol:@"photo" action:@selector(photos)];
    [self button:SGL(@"settings.artist.logo.files", @"Choose from Files") symbol:@"folder" action:@selector(files)];
    if (self.albumURI) {
        if (self.logoRevision) [self button:automaticTitle() symbol:@"arrow.uturn.backward" action:@selector(automatic)];
        return;
    }
    BOOL automatic = _edit && !_edit.revisionID;
    UIButton *button = [self button:automaticTitle() symbol:automatic ? @"checkmark" : @"arrow.uturn.backward" action:@selector(automatic)];
    if (automatic) button.accessibilityTraits |= UIAccessibilityTraitSelected;
}
- (void)failure:(NSError *)error reason:(NSString *)reason {
    if ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSUserCancelledError)
        reason = staleProblem();
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.artist.logo.failed", @"Logo not changed")
        message:reason preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}
- (BOOL)albumIsCurrent {
    NSDictionary *logos = SGAlbumLogoRevisions(nil);
    NSString *revision = logos[self.albumURI];
    NSNumber *generation = SGAlbumCoverGeneration(self.albumURI);
    return logos && (revision == self.logoRevision || [revision isEqual:self.logoRevision]) &&
        (generation == self.coverGeneration || [generation isEqual:self.coverGeneration]);
}
- (BOOL)canEdit {
    if (_submitting) return NO;
    if (!self.current()) { [self close]; return NO; }
    if (self.albumURI) {
        if ([self albumIsCurrent]) return YES;
        [self failure:nil reason:staleProblem()];
        return NO;
    }
    if (_edit.superseded) { [self failure:nil reason:staleProblem()]; return NO; }
    if (_edit) return YES;
    [self failure:nil reason:SGL(@"settings.artist.logo.unavailable", @"Custom logo storage is unavailable.")]; return NO;
}
- (void)automatic {
    if (![self canEdit]) return;
    if (self.albumURI) {
        NSError *error = nil;
        if (SGArtworkForget(SGArtworkAlbumLogo, @[self.albumURI], &error)) [self close];
        else [self failure:error reason:writeProblem()];
        return;
    }
    if (!_edit.revisionID) { [self close]; return; }
    [self write:^BOOL(NSError **error) { return [self.edit remove:error]; }];
}
- (void)loading {
    [self discard];
    _foreground = nil;
    _editingCover = NO;
    _albumPNG = nil;
    _coverPreview = nil;
    _savedLook = NO;
    [self page:editTitle()];
    [self label:SGL(@"settings.artist.logo.loading", @"Loading image…")];
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [_stack addArrangedSubview:spinner];
    [spinner startAnimating];
    _work = [NSProgress progressWithTotalUnitCount:-1];
}
- (BOOL)active {
    return !_work.cancelled && self.anchor.window && self.current() && self.navigationController.presentingViewController;
}
- (void)afterDismissalDecision:(dispatch_block_t)finish {
    UINavigationController *nav = self.navigationController;
    if (!nav.isBeingDismissed) { finish(); return; }
    id<UIViewControllerTransitionCoordinator> coordinator = nav.transitionCoordinator;
    if (!coordinator) { [self discard]; finish(); return; }
    // The return value describes the animation, not whether completion will run.
    [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (!context.isCancelled) [self discard];
        finish();
    }];
}
- (void)editCover { [self loadSaved:YES]; }
- (void)editSaved { [self loadSaved:NO]; }
- (void)loadSaved:(BOOL)cover {
    if (![self canEdit]) return;
    [self loading];
    NSProgress *selection = _work;
    _editingCover = cover;
    void (^display)(UIImage *, CGRect, NSError *, SGRLogoLook *, BOOL) = ^(UIImage *image, CGRect ink, NSError *error, SGRLogoLook *look, BOOL transparent) {
        [self afterDismissalDecision:^{
            if (selection.cancelled) return;
            if (![self active]) { [self close]; return; }
            if (self.edit.superseded) { [self menu]; [self failure:nil reason:staleProblem()]; return; }
            if (self.albumURI && ![self albumIsCurrent]) { [self menu]; [self failure:nil reason:staleProblem()]; return; }
            if (!image) { [self menu]; [self failure:error reason:imageProblem()]; return; }
            self->_image = image; self->_ink = ink; self->_draft = self.edit ? self.edit.adjustments : defaultDraft();
            self->_transparent = transparent;
            self->_savedLook = look != nil;
            self->_look = look ?: [SGRLogoLook new];
            SGArtworkKind kind = cover ? SGArtworkCover : self.albumURI ? SGArtworkAlbumLogo : SGArtworkArtistLogo;
            NSDictionary *record = SGArtworkRecord(kind, self.albumURI ?: self.edit.artistURI);
            self->_design = SGArtworkReadDesign(record);
            if (record) self->_draft.scale = self->_design.scale;
            [self editor];
        }];
    };
    NSString *revision = self.albumURI ? SGRAlbumLogoLookID(self.albumURI, self.logoRevision) : self.edit.revisionID;
    void (^show)(UIImage *, CGRect, NSError *) = ^(UIImage *image, CGRect ink, NSError *error) {
        if (cover || !image) { display(image, ink, error, nil, NO); return; }
        SGArtistLogoPerformMedia(^{
            SGRLogoLook *look = [SGRLogoLook readAt:SGRLogoFolder(revision)];
            BOOL clear = look.frames ? look.frames.clear : SGRLogoHasTransparency(image);
            dispatch_async(dispatch_get_main_queue(), ^{ display(image, ink, error, look, clear); });
        });
    };
    if (cover) {
        NSURL *file = SGAlbumCoverPassiveStillURL(self.albumURI);
        SGArtistLogoPerformMedia(^{
            UIImage *image = file ? [UIImage imageWithContentsOfFile:file.path] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{ show(image, CGRectZero, nil); });
        });
    } else if (self.albumURI) {
        SGAlbumLogoRead(self.albumURI, ^(UIImage *image) { show(image, CGRectMake(0,0,1,1), nil); });
    } else SGArtistLogoReadOriginal(self.edit, show);
}
- (void)photos {
    if (![self canEdit]) return;
    PHPickerConfiguration *config = [PHPickerConfiguration new];
    config.filter = PHPickerFilter.imagesFilter; config.selectionLimit = 1;
    config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    SGPresentDark(picker);
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)files {
    if (![self canEdit]) return;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage] asCopy:NO];
    picker.delegate = self;
    SGPresentDark(picker);
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)copied:(NSURL *)file error:(NSError *)reason progress:(NSProgress *)progress {
    __block SGRLogoFrames *frames;
    void (^finish)(NSData *, CGRect, NSError *) = ^(NSData *png, CGRect rect, NSError *error) {
        UIImage *image = png ? [UIImage imageWithData:png] : nil;
        BOOL transparent = frames ? frames.clear : image && SGRLogoHasTransparency(image);
        if (image && self.albumURI && !frames && !transparent && !progress.cancelled) {
            image = SGArtistLogoForeground(image, &rect);
            png = UIImagePNGRepresentation(image);
            transparent = SGRLogoHasTransparency(image);
            if (!png) image = nil;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self afterDismissalDecision:^{
                BOOL stale = self.edit.superseded || (self.albumURI && ![self albumIsCurrent]);
                if (progress.cancelled || !image || ![self active] || stale) {
                    if (file) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
                    if (progress.cancelled) return;
                    if (![self active]) { [self close]; return; }
                    [self menu];
                    if (stale) [self failure:nil reason:staleProblem()];
                    else if ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadTooLargeError)
                        [self failure:error reason:SGL(@"studio.logo.large", @"This image is too large. Try a smaller image or a shorter animation.")];
                    else if (!([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSUserCancelledError)) [self failure:error reason:imageProblem()];
                    return;
                }
                self->_file = file; self->_ink = rect; self->_image = image; self->_draft = defaultDraft();
                self->_design = SGArtworkDefault;
                self->_transparent = transparent;
                self->_look = [SGRLogoLook new];
                self->_look.frames = frames;
                if (frames) self->_look.trim = frames.ink;
                else if (self.albumURI) self->_look.trim = rect;
                else self->_draft.trim = YES;
                if (self.albumURI) self->_albumPNG = png;
                [self editor];
            }];
        });
    };
    if (!file) finish(nil, CGRectZero, reason);
    else SGArtistLogoPerformMedia(^{
        NSError *error = nil;
        frames = [SGRLogoFrames readPick:file progress:progress error:&error];
        if (frames && ![UIImagePNGRepresentation(frames.poster) writeToURL:file options:NSDataWritingAtomic error:&error]) {
            finish(nil, CGRectZero, error);
            return;
        }
        if (error) finish(nil, CGRectZero, error);
        else SGArtistLogoNormalize(file, progress, finish);
    });
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSItemProvider *item = results.firstObject.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!item) return;
        [self loading];
        NSProgress *progress = self->_work;
        self->_provider = [item loadFileRepresentationForTypeIdentifier:UTTypeImage.identifier completionHandler:^(NSURL *url, NSError *error) {
            NSError *reason = error;
            NSURL *file = url ? SGArtistLogoCopyProviderFile(url, progress, &reason) : nil;
            [self copied:file error:reason progress:progress];
        }];
    }];
}
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    [self loading];
    NSProgress *progress = _work;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSURL *file = SGArtistLogoCopyScopedFile(url, progress, &error);
        [self copied:file error:error progress:progress];
    });
}

- (UISlider *)slider:(NSString *)title minimum:(CGFloat)minimum maximum:(CGFloat)maximum {
    [self label:title];
    UISlider *slider = [UISlider new];
    slider.accessibilityLabel = title;
    slider.minimumValue = minimum;
    slider.maximumValue = maximum;
    [slider addTarget:self action:@selector(adjust) forControlEvents:UIControlEventValueChanged];
    [_stack addArrangedSubview:slider];
    return slider;
}
- (void)editor {
    [self page:_editingCover ? SGL(@"studio.edit_cover", @"Edit Cover") : editTitle()];
    if (_editingCover) {
        _coverPreview = [UIImageView new];
        _coverPreview.contentMode = UIViewContentModeScaleAspectFit;
        [_coverPreview.heightAnchor constraintEqualToConstant:212].active = YES;
        [_stack addArrangedSubview:_coverPreview];
    } else {
        [self logoStage];
        [self logoControls];
        [self shaderControls];
    }
    _scale = [self slider:SGL(@"settings.artist.logo.scale", @"Scale") minimum:SGArtworkMinScale maximum:SGArtworkMaxScale];
    _x = [self slider:SGL(@"studio.x", @"Horizontal focus") minimum:0 maximum:1];
    _y = [self slider:SGL(@"studio.y", @"Vertical focus") minimum:0 maximum:1];
    [self label:SGL(@"studio.effect", @"Design effect")];
    _effect = [UIButton buttonWithType:UIButtonTypeSystem];
    _effect.configuration = UIButtonConfiguration.tintedButtonConfiguration;
    _effect.showsMenuAsPrimaryAction = YES;
    [_effect.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [_stack addArrangedSubview:_effect];
    if (!self.albumURI) [self artistControls];
    [self button:SGL(@"common.reset", @"Reset") symbol:@"arrow.counterclockwise" action:@selector(reset)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"common.save", @"Save")
        style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    [self updateControls];
}
- (void)logoStage {
    SGRLogoStage *stage = [SGRLogoStage new];
    stage.accessibilityElementsHidden = YES;
    stage.anchor = self.anchor;
    stage.backgroundColor = self.field;
    stage.clipsToBounds = YES;
    [_stack addArrangedSubview:stage];
    _preview = [SGRHeaderInfo new];
    _preview.largeTitle = !self.albumURI;
    _preview.pinnedTop = 16;
    [_preview showTitle:self.albumTitle ?: self.artist creator:nil length:nil about:nil];
    stage.preview = _preview;
    __weak SGRLogoStage *weakStage = stage;
    _preview.titleGeometryChanged = ^{ [weakStage setNeedsLayout]; };
    [stage addSubview:_preview];
}
- (void)logoControls {
    [self label:SGL(@"studio.trim", @"Crop logo")];
    _crop = [SGRLogoTrimView new];
    [_crop.heightAnchor constraintEqualToConstant:212].active = YES;
    [_stack addArrangedSubview:_crop];
    __weak typeof(self) weak = self;
    _crop.changed = ^(CGRect trim) {
        SGRArtistLogoSheet *sheet = weak;
        if (!sheet) return;
        sheet->_look.trim = trim;
        sheet->_trim.on = NO;
        [sheet adjust];
    };
    _size = [self slider:SGL(@"studio.logo.size", @"Logo size") minimum:SGArtworkMinScale maximum:_preview.titleImageMostScale];
    _place = [self slider:SGL(@"studio.logo.position", @"Horizontal position") minimum:-1 maximum:1];
    _color = [UIColorWell new];
    _color.supportsAlpha = NO;
    _color.title = SGL(@"studio.logo.color", @"Custom color");
    _color.accessibilityLabel = _color.title;
    [_color addTarget:self action:@selector(customColor) forControlEvents:UIControlEventValueChanged];
    [self label:_color.title];
    [_color.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [_stack addArrangedSubview:_color];
}
- (void)customColor {
    _look.color = _color.selectedColor;
    _tint.selectedSegmentIndex = UISegmentedControlNoSegment;
    [self adjust];
}
// The logo effect the page this logo goes on draws it with: an album's follows the artist pick while it is on.
- (SGRLogoEffect)shaderInForce {
    return self.albumURI ? SGRAlbumLogoEffect() : SGRArtistLogoEffect();
}
- (void)shaderControls {
    [self label:SGL(@"studio.logo.shader", @"Logo shader")];
    _shader = [self button:@"" symbol:@"sparkles" action:@selector(chooseShader)];
}
- (void)showShader {
    UIButtonConfiguration *config = _shader.configuration;
    config.title = SGRLogoEffectNames()[[self shaderInForce]];
    _shader.configuration = config;
    SGRLogoEffectApply(_preview, [self shaderInForce]);
}
- (void)chooseShader {
    if (self.presentedViewController) return;
    SGRLogoShaderPicker *picker = [[SGRLogoShaderPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    picker.sample = _preview.titleImageView.image;
    picker.field = self.field;
    picker.chosen = [self shaderInForce];
    __weak typeof(self) weak = self;
    BOOL album = self.albumURI != nil;
    picker.picked = ^(SGRLogoEffect effect) {
        if (album && effect == SGRLogoEffectOff) SGSetEnabled(SGRKeyAlbumLogoEffect, NO);
        else {
            if (effect != SGRArtistLogoEffect()) SGSetInt(SGRKeyArtistLogoEffect, effect);
            if (album) SGSetEnabled(SGRKeyAlbumLogoEffect, YES);
        }
        [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistLookDidChange object:nil];
        [weak showShader];
    };
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:picker];
    navigation.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    navigation.sheetPresentationController.prefersGrabberVisible = YES;
    SGPresentDark(navigation);
    [self presentViewController:navigation animated:YES completion:nil];
}
- (void)selectTint {
    _look.color = nil;
    [self adjust];
}
- (void)artistControls {
    if (@available(iOS 17.0, *)) {
        if (!_look.frames) {
            NSString *title = SGL(@"settings.artist.logo.remove_background", @"Remove background");
            [self label:title];
            _removeBackground = [UISwitch new];
            _removeBackground.accessibilityLabel = title;
            [_removeBackground addTarget:self action:@selector(selectBackground) forControlEvents:UIControlEventValueChanged];
            [_stack addArrangedSubview:_removeBackground];
        }
    }
    NSString *trim = SGL(@"settings.artist.logo.trim", @"Trim transparent edges");
    [self label:trim];
    _trim = [UISwitch new];
    _trim.accessibilityLabel = trim;
    [_trim addTarget:self action:@selector(trimEdges) forControlEvents:UIControlEventValueChanged];
    [_stack addArrangedSubview:_trim];
    _offset = [self slider:SGL(@"settings.artist.logo.offset", @"Vertical offset") minimum:-32 maximum:32];
    NSString *tint = SGL(@"settings.artist.logo.tint", @"Tint");
    [self label:tint];
    _tint = [[UISegmentedControl alloc] initWithItems:@[SGL(@"settings.artist.logo.original", @"Original"),
        SGL(@"settings.artist.logo.white", @"White"), SGL(@"settings.artist.logo.accent", @"Accent")]];
    _tint.accessibilityLabel = tint;
    [_tint addTarget:self action:@selector(selectTint) forControlEvents:UIControlEventValueChanged];
    [_stack addArrangedSubview:_tint];
}
- (void)trimEdges {
    _look.trim = _trim.on && _look.frames ? _look.frames.ink : CGRectMake(0,0,1,1);
    [self adjust];
}
- (void)effectMenu {
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weak = self;
    SGArtworkEffect last = self.albumURI && !_editingCover ? SGArtworkWhiteLogo : SGArtworkMonochrome;
    for (SGArtworkEffect effect = SGArtworkOriginal; effect <= last; effect++) {
        UIAction *item = [UIAction actionWithTitle:SGArtworkEffectName(effect) image:nil identifier:nil handler:^(UIAction *action) {
            SGRArtistLogoSheet *sheet = weak;
            if (!sheet) return;
            sheet->_design.effect = effect;
            [sheet effectMenu];
            [sheet adjust];
        }];
        if (_design.effect == effect) item.state = UIMenuElementStateOn;
        [actions addObject:item];
    }
    _effect.menu = [UIMenu menuWithChildren:actions];
    [_effect setTitle:SGArtworkEffectName(_design.effect) forState:UIControlStateNormal];
}
- (void)updateControls {
    [self effectMenu];
    _x.value = _design.x; _y.value = _design.y;
    _trim.on = _look.frames ? CGRectEqualToRect(_look.trim, _look.frames.ink) : _draft.trim;
    _scale.value = _draft.scale; _offset.value = _draft.offsetY;
    _tint.selectedSegmentIndex = _look.color ? UISegmentedControlNoSegment : _draft.tint;
    _size.value = _look.size;
    _place.value = _look.place;
    _color.selectedColor = _look.color ?: SGRAccent();
    _removeBackground.on = _draft.removeBackground;
    [self selectBackground];
}
- (void)selectBackground {
    [_selection cancel];
    self.navigationItem.prompt = nil;
    _draft.removeBackground = _removeBackground.on;
    [self adjust];
    BOOL pending = _draft.removeBackground && !_foreground;
    self.navigationItem.rightBarButtonItem.enabled = !pending;
    if (!pending) return;
    __weak typeof(self) weak = self;
    _selection = SGArtistLogoPreviewForeground(_image, _ink, ^(UIImage *image, CGRect ink) {
        SGRArtistLogoSheet *sheet = weak;
        if (!sheet) return;
        NSProgress *selection = sheet->_selection;
        [sheet afterDismissalDecision:^{
            if (selection.cancelled || ![sheet active] || sheet.edit.superseded) return;
            if (image == sheet->_image) {
                [sheet->_removeBackground setOn:NO animated:YES];
                sheet->_draft.removeBackground = NO;
                sheet.navigationItem.prompt = SGL(@"settings.artist.logo.no_subject", @"Couldn’t isolate a subject. Keeping the original logo.");
            } else {
                sheet->_foreground = image;
                sheet->_foregroundInk = ink;
            }
            [sheet adjust];
            sheet.navigationItem.rightBarButtonItem.enabled = YES;
        }];
    });
}
- (void)reset {
    _design = SGArtworkDefault;
    _draft = defaultDraft();
    SGRLogoFrames *frames = _look.frames;
    _look = [SGRLogoLook new];
    _look.frames = frames;
    [self updateControls];
}
- (void)adjust {
    _draft.trim = _trim.on && !_look.frames; _draft.scale = _scale.value; _draft.offsetY = _offset.value;
    _draft.tint = _look.color ? SGArtistLogoTintOriginal : _tint.selectedSegmentIndex;
    _scale.accessibilityValue = [NSString stringWithFormat:SGL(@"settings.artist.logo.percent", @"%.0f percent"), 100 * _draft.scale];
    _offset.accessibilityValue = [NSString stringWithFormat:SGL(@"settings.artist.logo.points", @"%.1f points"), _draft.offsetY];
    BOOL cut = _draft.removeBackground && _foreground;
    _design = SGArtworkClamp((SGArtworkDesign){_x.value, _y.value, _draft.scale, _design.effect});
    if (_editingCover) {
        _coverPreview.image = SGArtworkRender(_image, _design, 480, YES);
        return;
    }
    CGRect ink = cut ? _foregroundInk : _ink;
    UIImage *master = cut ? _foreground : _image;
    _crop.picture = master;
    _crop.trim = _draft.trim ? ink : _look.trim;
    _look.place = _place.value;
    _look.size = _size.value;
    _color.enabled = _transparent || cut;
    if (!_color.enabled && !_draft.removeBackground) {
        _look.color = nil;
        if (_tint.selectedSegmentIndex == UISegmentedControlNoSegment) _tint.selectedSegmentIndex = SGArtistLogoTintOriginal;
    }
    SGArtistLogoAdjustments adjustments = _draft;
    UIImage *image = SGRLogoRender(master, _look, _design, &ink, &adjustments, SGRAccent());
    SGRStopLogo(_preview);
    [_preview showTitleImage:image trimRect:ink adjustments:adjustments];
    SGRPlayLogo(_preview, _look, _design, _draft, SGRAccent());
    [self showShader];
}
- (void)setSubmitting:(BOOL)submitting {
    _submitting = submitting;
    self.navigationController.modalInPresentation = submitting;
    self.navigationItem.rightBarButtonItem.enabled = !submitting;
    self.navigationItem.leftBarButtonItem.enabled = !submitting;
    _stack.userInteractionEnabled = !submitting;
}
- (void)finished:(NSError *)error {
    if (!error || !self.current()) { [self close]; return; }
    [self setSubmitting:NO];
    [self failure:error reason:writeProblem()];
}
- (void)write:(BOOL (^)(NSError **))operation {
    [self setSubmitting:YES];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        operation(&error);
        dispatch_async(dispatch_get_main_queue(), ^{ [self finished:error]; });
    });
}
- (void)save {
    if (![self canEdit]) return;
    if (!_editingCover && (_look.active || _savedLook)) {
        [self setSubmitting:YES];
        NSString *revision = self.albumURI ? NSUUID.UUID.UUIDString : _edit.replacementRevisionID;
        SGRReserveLogoRevision(revision);
        NSURL *folder = SGRLogoFolder(revision);
        SGRLogoLook *look = _look;
        UIImage *master = _image;
        NSURL *file = _file;
        SGArtistLogoPerformMedia(^{
            NSError *error = nil;
            NSData *png = UIImagePNGRepresentation(master);
            BOOL staged = png && (!look.active || (folder && [look writeTo:folder error:&error]));
            NSURL *replacement = file;
            if (staged && !self.albumURI && !replacement) {
                replacement = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
                staged = [png writeToURL:replacement options:NSDataWritingWithoutOverwriting error:&error];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                void (^complete)(NSError *) = ^(NSError *failure) {
                    // Do not retire a possible winner while the Studio store is unavailable.
                    BOOL keep = !failure || (self.albumURI && !SGAlbumLogoRevisions(nil));
                    SGRFinishLogoRevision(revision, keep);
                    if (replacement && !file) [NSFileManager.defaultManager removeItemAtURL:replacement error:nil];
                    [self finished:failure];
                };
                if (!staged || ![self active] || self.edit.superseded || (self.albumURI && ![self albumIsCurrent])) {
                    complete(error ?: [NSError errorWithDomain:NSCocoaErrorDomain code:staged ? NSUserCancelledError : NSFileWriteUnknownError userInfo:nil]);
                    return;
                }
                if (!self.albumURI) {
                    SGArtworkSaveArtist(self.edit, self.artist, replacement, self->_work, self->_draft, self->_design, complete);
                    return;
                }
                NSError *why = nil;
                BOOL saved = SGRSaveAlbumLogo(self.albumURI, self.logoRevision, self.albumTitle, self.artist,
                                              self->_design, png, look.active ? revision : nil, &why);
                complete(saved ? nil : why ?: [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:nil]);
            });
        });
        return;
    }
    if (self.albumURI) {
        NSError *error = nil;
        BOOL saved = _editingCover
            ? SGArtworkSave(SGArtworkCover, self.albumURI, self.albumTitle, self.artist, _design, nil, &error)
            : SGRSaveAlbumLogo(self.albumURI, self.logoRevision, self.albumTitle, self.artist, _design, _albumPNG, nil, &error);
        if (saved) [self close];
        else [self failure:error reason:writeProblem()];
        return;
    }
    [self setSubmitting:YES];
    SGArtworkSaveArtist(_edit, self.artist, _file, _work, _draft, _design, ^(NSError *error) {
        [self finished:error];
    });
}
@end

static void presentSheet(UIViewController *presenter, SGRArtistLogoSheet *sheet) {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(nav);
    nav.presentationController.delegate = sheet;
    if (!sheet.current() || sheet.edit.superseded) return;
    [presenter presentViewController:nav animated:YES completion:nil];
}
static SGRArtistLogoSheet *studioSheet(UIViewController *owner, SGArtworkKind kind) {
    SGRArtistLogoSheet *sheet = [SGRArtistLogoSheet new];
    sheet.anchor = owner.view;
    sheet.field = UIColor.secondarySystemBackgroundColor;
    sheet.initialKind = kind;
    __weak UIViewController *weak = owner;
    sheet.current = ^BOOL{ return weak.viewIfLoaded.window != nil; };
    return sheet;
}
void SGROpenAlbumStudio(UIViewController *owner, NSString *uri, NSString *album, NSString *artist, SGArtworkKind kind) {
    SGRArtistLogoSheet *sheet = studioSheet(owner, kind);
    sheet.albumURI = uri;
    sheet.albumTitle = album.length ? album : uri;
    sheet.artist = artist;
    sheet.coverGeneration = SGAlbumCoverGeneration(uri);
    sheet.logoRevision = SGAlbumLogoRevisions(nil)[uri];
    presentSheet(owner, sheet);
}
void SGREditSavedArtistLogo(UIViewController *owner, NSString *uri, NSString *name) {
    SGRArtistLogoSheet *sheet = studioSheet(owner, SGArtworkArtistLogo);
    sheet.artist = name;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:uri error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (owner.presentedViewController) return;
            sheet.edit = edit;
            presentSheet(owner, sheet);
        });
    });
}
void SGRChooseArtistLogo(UIView *anchor, SGArtistLogoEdit *edit, NSString *name, UIColor *field, BOOL (^current)(void)) {
    UIResponder *owner = anchor;
    while (owner && ![owner isKindOfClass:UIViewController.class]) owner = owner.nextResponder;
    UIViewController *presenter = (UIViewController *)owner;
    if (!anchor.window || !current() || ![anchor isDescendantOfView:presenter.viewIfLoaded] || presenter.presentedViewController) return;
    [[UIImpactFeedbackGenerator new] impactOccurred];
    SGRArtistLogoSheet *sheet = [SGRArtistLogoSheet new];
    sheet.anchor = anchor; sheet.current = current; sheet.artist = name; sheet.field = field;
    sheet.edit = edit;
    presentSheet(presenter, sheet);
}
