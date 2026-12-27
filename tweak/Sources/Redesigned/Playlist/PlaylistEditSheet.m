// Playlist redesign: modal editor for local playlist name & description overrides, with cover shortcut and native editor fallback.
#import "PlaylistEditSheet.h"
#import "Playlist.h"
#import "PlaylistCover.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

static NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *loadEdits(void) {
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlaylistEdits];
    return SGRPlaylistEditsValid(raw) ? raw : @{};
}

void SGRPlaylistSaveEdit(NSString *uri, NSString *name, NSString *description) {
    if (!SGSpotifyValidURI(uri, @"playlist")) return;
    NSMutableDictionary *all = [loadEdits() mutableCopy];
    NSMutableDictionary<NSString *, NSString *> *entry = [NSMutableDictionary dictionary];
    NSString *trimmedName = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *trimmedDesc = [description stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmedName.length) entry[@"name"] = trimmedName;
    if (description != nil) entry[@"description"] = trimmedDesc ?: @"";
    if (entry.count) all[uri] = [entry copy];
    else [all removeObjectForKey:uri];
    if (all.count) [NSUserDefaults.standardUserDefaults setObject:[all copy] forKey:SGRKeyPlaylistEdits];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyPlaylistEdits];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlaylistEditsDidChange object:uri];
}

void SGRPlaylistClearEdit(NSString *uri) {
    if (!SGSpotifyValidURI(uri, @"playlist")) return;
    NSMutableDictionary *all = [loadEdits() mutableCopy];
    if (!all[uri]) return;
    [all removeObjectForKey:uri];
    if (all.count) [NSUserDefaults.standardUserDefaults setObject:[all copy] forKey:SGRKeyPlaylistEdits];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyPlaylistEdits];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlaylistEditsDidChange object:uri];
}

@interface SGRPlaylistEditController : UIViewController <UITextViewDelegate>
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, copy) NSString *spotifyName;
@property (nonatomic, copy) NSString *spotifyDescription;
@property (nonatomic, weak) UIView *anchor;
@property (nonatomic, copy) dispatch_block_t nativeEditAction;
@end

@implementation SGRPlaylistEditController {
    UIScrollView *_scroll;
    UIStackView *_stack;
    UITextField *_nameField;
    UITextView *_descView;
    UILabel *_descPlaceholder;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.playlist.edit.title", @"Edit playlist");
    SGRThemePalette *palette = SGRThemeForPage(nil);
    BOOL light = palette && palette.style == UIUserInterfaceStyleLight;
    self.view.backgroundColor = light ? UIColor.systemGroupedBackgroundColor : UIColor.systemBackgroundColor;

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"common.cancel", @"Cancel")
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(sgr_cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"common.save", @"Save")
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(sgr_save)];

    _scroll = [UIScrollView new];
    _scroll.alwaysBounceVertical = YES;
    _scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_scroll];

    _stack = [UIStackView new];
    _stack.axis = UILayoutConstraintAxisVertical;
    _stack.spacing = 14;
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [_scroll addSubview:_stack];

    [NSLayoutConstraint activateConstraints:@[
        [_scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [_scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_stack.topAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.topAnchor constant:20],
        [_stack.leadingAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.leadingAnchor constant:20],
        [_stack.trailingAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.trailingAnchor constant:-20],
        [_stack.bottomAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.bottomAnchor constant:-28],
    ]];

    NSDictionary<NSString *, NSString *> *existing = SGRPlaylistEditForURI(self.uri);
    UIColor *fieldBG = light ? UIColor.secondarySystemGroupedBackgroundColor : UIColor.secondarySystemBackgroundColor;

    UILabel *nameLabel = [self sectionHeader:SGL(@"settings.playlist.edit.name", @"Name")];
    [_stack addArrangedSubview:nameLabel];

    UIView *nameBox = [self roundedContainerWithColor:fieldBG];
    _nameField = [UITextField new];
    _nameField.translatesAutoresizingMaskIntoConstraints = NO;
    _nameField.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _nameField.adjustsFontForContentSizeCategory = YES;
    _nameField.textColor = UIColor.labelColor;
    _nameField.placeholder = self.spotifyName ?: SGL(@"settings.playlist.edit.name_placeholder", @"Playlist name");
    _nameField.text = existing[@"name"] ?: self.spotifyName;
    _nameField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _nameField.returnKeyType = UIReturnKeyNext;
    [nameBox addSubview:_nameField];
    [NSLayoutConstraint activateConstraints:@[
        [_nameField.topAnchor constraintEqualToAnchor:nameBox.topAnchor constant:12],
        [_nameField.bottomAnchor constraintEqualToAnchor:nameBox.bottomAnchor constant:-12],
        [_nameField.leadingAnchor constraintEqualToAnchor:nameBox.leadingAnchor constant:14],
        [_nameField.trailingAnchor constraintEqualToAnchor:nameBox.trailingAnchor constant:-14],
    ]];
    [_stack addArrangedSubview:nameBox];

    UILabel *descLabel = [self sectionHeader:SGL(@"settings.playlist.description", @"Description")];
    [_stack addArrangedSubview:descLabel];

    UIView *descBox = [self roundedContainerWithColor:fieldBG];
    _descView = [UITextView new];
    _descView.translatesAutoresizingMaskIntoConstraints = NO;
    _descView.backgroundColor = UIColor.clearColor;
    _descView.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _descView.adjustsFontForContentSizeCategory = YES;
    _descView.textColor = UIColor.labelColor;
    _descView.textContainerInset = UIEdgeInsetsMake(12, 10, 12, 10);
    _descView.delegate = self;
    _descView.text = existing[@"description"] ?: (self.spotifyDescription ?: @"");
    [descBox addSubview:_descView];

    _descPlaceholder = [UILabel new];
    _descPlaceholder.translatesAutoresizingMaskIntoConstraints = NO;
    _descPlaceholder.font = _descView.font;
    _descPlaceholder.adjustsFontForContentSizeCategory = YES;
    _descPlaceholder.textColor = UIColor.placeholderTextColor;
    _descPlaceholder.text = SGL(@"settings.playlist.edit.description_placeholder", @"Add a description");
    _descPlaceholder.hidden = _descView.text.length > 0;
    [descBox addSubview:_descPlaceholder];

    [NSLayoutConstraint activateConstraints:@[
        [_descView.topAnchor constraintEqualToAnchor:descBox.topAnchor],
        [_descView.bottomAnchor constraintEqualToAnchor:descBox.bottomAnchor],
        [_descView.leadingAnchor constraintEqualToAnchor:descBox.leadingAnchor],
        [_descView.trailingAnchor constraintEqualToAnchor:descBox.trailingAnchor],
        [_descView.heightAnchor constraintGreaterThanOrEqualToConstant:110],
        [_descPlaceholder.topAnchor constraintEqualToAnchor:descBox.topAnchor constant:12],
        [_descPlaceholder.leadingAnchor constraintEqualToAnchor:descBox.leadingAnchor constant:15],
        [_descPlaceholder.trailingAnchor constraintLessThanOrEqualToAnchor:descBox.trailingAnchor constant:-15],
    ]];
    [_stack addArrangedSubview:descBox];

    UILabel *note = [UILabel new];
    note.numberOfLines = 0;
    note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    note.adjustsFontForContentSizeCategory = YES;
    note.textColor = UIColor.secondaryLabelColor;
    note.text = SGL(@"settings.playlist.edit.note", @"Changes are saved on this device without modifying Spotify.");
    [_stack addArrangedSubview:note];

    if (SGSpotifyValidURI(self.uri, @"playlist") && self.anchor.window) {
        [_stack addArrangedSubview:[self actionButtonWithTitle:SGL(@"settings.playlist.edit.change_cover", @"Change cover")
                                                        symbol:@"photo"
                                                   destructive:NO
                                                        action:@selector(sgr_changeCover)]];
    }
    if (self.nativeEditAction) {
        [_stack addArrangedSubview:[self actionButtonWithTitle:SGL(@"settings.playlist.edit.native", @"Open Spotify’s editor")
                                                        symbol:@"slider.horizontal.3"
                                                   destructive:NO
                                                        action:@selector(sgr_openNative)]];
    }
    if (existing) {
        [_stack addArrangedSubview:[self actionButtonWithTitle:SGL(@"settings.playlist.edit.reset", @"Reset to Spotify’s name & description")
                                                        symbol:@"arrow.counterclockwise"
                                                   destructive:YES
                                                        action:@selector(sgr_reset)]];
    }
}

- (UILabel *)sectionHeader:(NSString *)title {
    UILabel *label = [UILabel new];
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = UIColor.secondaryLabelColor;
    label.text = title;
    return label;
}

- (UIView *)roundedContainerWithColor:(UIColor *)color {
    UIView *box = [UIView new];
    box.backgroundColor = color;
    box.layer.cornerRadius = SGRRadiusCard;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    box.clipsToBounds = YES;
    return box;
}

- (UIButton *)actionButtonWithTitle:(NSString *)title symbol:(NSString *)symbol destructive:(BOOL)destructive action:(SEL)action {
    UIButtonConfiguration *config = UIButtonConfiguration.tintedButtonConfiguration;
    config.title = title;
    config.image = [UIImage systemImageNamed:symbol];
    config.imagePadding = 8;
    config.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    config.baseForegroundColor = destructive ? UIColor.systemRedColor : UIColor.labelColor;
    config.baseBackgroundColor = destructive ? [UIColor.systemRedColor colorWithAlphaComponent:0.16] : UIColor.secondarySystemFillColor;
    config.contentInsets = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)textViewDidChange:(UITextView *)textView {
    _descPlaceholder.hidden = textView.text.length > 0;
}

- (void)sgr_cancel {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)sgr_save {
    NSString *name = _nameField.text ?: @"";
    NSString *desc = _descView.text ?: @"";
    BOOL sameName = [name isEqualToString:self.spotifyName ?: @""];
    BOOL sameDesc = [desc isEqualToString:self.spotifyDescription ?: @""];
    if (sameName && sameDesc) SGRPlaylistClearEdit(self.uri);
    else SGRPlaylistSaveEdit(self.uri, name, desc);
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)sgr_changeCover {
    UIView *anchor = self.anchor;
    NSString *uri = self.uri;
    [self dismissViewControllerAnimated:YES completion:^{
        if (anchor.window) SGRPlaylistCoverMenu(anchor, uri);
    }];
}

- (void)sgr_openNative {
    dispatch_block_t run = self.nativeEditAction;
    [self dismissViewControllerAnimated:YES completion:^{
        if (run) run();
    }];
}

- (void)sgr_reset {
    SGRPlaylistClearEdit(self.uri);
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

@implementation SGRPlaylistEditSheet
+ (void)presentForURI:(NSString *)uri
          spotifyName:(NSString *)spotifyName
   spotifyDescription:(NSString *)spotifyDescription
               anchor:(UIView *)anchor
     nativeEditAction:(dispatch_block_t)nativeEditAction {
    SGRPlaylistPresentEditSheet(uri, spotifyName, spotifyDescription, anchor, nativeEditAction);
}
@end

void SGRPlaylistPresentEditSheet(NSString *uri, NSString *spotifyName, NSString *spotifyDescription,
                                 UIView *anchor, dispatch_block_t nativeEditAction) {
    UIViewController *top = SGTopController();
    if (!top || !SGSpotifyValidURI(uri, @"playlist")) return;
    SGRPlaylistEditController *editor = [SGRPlaylistEditController new];
    editor.uri = uri;
    editor.spotifyName = spotifyName;
    editor.spotifyDescription = spotifyDescription;
    editor.anchor = anchor;
    editor.nativeEditAction = nativeEditAction;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:editor];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(nav);
    [top presentViewController:nav animated:YES completion:nil];
}
