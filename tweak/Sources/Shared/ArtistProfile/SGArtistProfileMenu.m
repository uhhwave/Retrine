#import "SGArtistProfileMenu.h"
#import "SGArtistProfileStore.h"
#import "SGArtistIdentity.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import <PhotosUI/PhotosUI.h>

static char bindingKey, pickerKey, rowKey;
static NSString *editTitle(void) {
    return SGL(@"settings.artist.profile.edit", @"Edit artist photo or video");
}
static void notice(BOOL busy) {
    [SGGlassNotice showIn:SGTopController().view.window
        title:busy ? SGL(@"settings.artist.profile.busy", @"Preparing artist artwork…") :
                     SGL(@"settings.artist.profile.error", @"Couldn’t update artist artwork. Check the file and available storage.")
        detail:nil symbol:busy ? @"hourglass" : @"exclamationmark.circle"];
}

static UIViewController *artistPickerPresenter(void) {
    UIViewController *top = SGTopController();
    if (!top || top.presentedViewController || top.isBeingDismissed || top.isBeingPresented ||
        [top isKindOfClass:PHPickerViewController.class] || [top isKindOfClass:UIDocumentPickerViewController.class] ||
        [top isKindOfClass:UIAlertController.class]) return nil;
    return top;
}

@interface SGArtistPicker : NSObject <UIDocumentPickerDelegate, PHPickerViewControllerDelegate>
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, weak) UIView *header;
@end

@implementation SGArtistPicker
- (BOOL)current {
    return _account && _account == SGAccountScope.current && [_uri isEqual:SGArtistIdentity(_header)];
}
- (SGArtistProfileEdit *)begin {
    if (![self current]) return nil;
    SGArtistProfileEdit *edit = [SGArtistProfileEdit begin:_uri account:_account];
    if (!edit && [self current]) notice(NO);
    return edit;
}
- (void)finish:(BOOL)success {
    if (!success) dispatch_async(dispatch_get_main_queue(), ^{ if ([self current]) notice(NO); });
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    SGArtistProfileEdit *edit = url ? [self begin] : nil;
    if (!edit) return;
    notice(YES);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL scoped = [url startAccessingSecurityScopedResource];
        __block BOOL ok = NO;
        NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
        [coordinator coordinateReadingItemAtURL:url options:NSFileCoordinatorReadingWithoutChanges error:nil byAccessor:^(NSURL *source) {
            UTType *type = nil;
            [source getResourceValue:&type forKey:NSURLContentTypeKey error:nil];
            if (!type) type = [UTType typeWithFilenameExtension:source.pathExtension.length ? source.pathExtension : url.pathExtension];
            ok = self.account == SGAccountScope.current && [edit importFile:source type:type];
        }];
        if (scoped) [url stopAccessingSecurityScopedResource];
        [self finish:ok];
    });
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSItemProvider *provider = results.firstObject.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!provider || ![self current]) return;
        UTType *type = nil;
        for (NSString *identifier in provider.registeredTypeIdentifiers) {
            UTType *candidate = [UTType typeWithIdentifier:identifier];
            if ([candidate conformsToType:UTTypeMovie] || [candidate conformsToType:UTTypeImage]) {
                type = candidate;
                break;
            }
        }
        if (!type) {
            notice(NO);
            return;
        }
        SGArtistProfileEdit *edit = [self begin];
        if (!edit) return;
        notice(YES);
        [provider loadFileRepresentationForTypeIdentifier:type.identifier completionHandler:^(NSURL *url, NSError *error) {
            if (self.account != SGAccountScope.current) return;
            NSFileManager *files = NSFileManager.defaultManager;
            NSURL *directory = [files.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
            if (error || !url.isFileURL || ![files createDirectoryAtURL:directory withIntermediateDirectories:NO
                    attributes:@{NSFilePosixPermissions:@0700} error:nil]) {
                [self finish:NO];
                return;
            }
            NSURL *file = [directory URLByAppendingPathComponent:@"media"];
            if (type.preferredFilenameExtension.length) file = [file URLByAppendingPathExtension:type.preferredFilenameExtension];
            BOOL copied = [files copyItemAtURL:url toURL:file error:nil];
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                BOOL ok = copied && self.account == SGAccountScope.current && [edit importFile:file type:type];
                [files removeItemAtURL:directory error:nil];
                [self finish:ok];
            });
        }];
    }];
}
- (void)pick:(BOOL)photos {
    if (![self current]) return;
    UIViewController *top = artistPickerPresenter();
    if (!top) return;
    UIViewController *sheet;
    if (photos) {
        PHPickerConfiguration *config = [PHPickerConfiguration new];
        config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        config.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter, PHPickerFilter.videosFilter]];
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.delegate = self;
        sheet = picker;
    } else {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage, UTTypeMovie] asCopy:NO];
        picker.delegate = self;
        sheet = picker;
    }
    objc_setAssociatedObject(sheet, &pickerKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGPresentDark(sheet);
    [top presentViewController:sheet animated:YES completion:nil];
}
- (void)show {
    UIView *header = _header;
    if (!header.window || ![self current]) return;
    UIViewController *top = artistPickerPresenter();
    if (!top) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:editTitle()
        message:SGL(@"settings.artist.profile.hint", @"Only for this account on this device. Videos loop silently for up to 30 seconds.")
        preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"settings.artist.logo.photos", @"Choose from Photos") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) { [self pick:YES]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"settings.artist.logo.files", @"Choose from Files") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) { [self pick:NO]; }]];
    if ([SGArtistProfile forArtist:_uri]) {
        [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive
            handler:^(UIAlertAction *action) {
                SGArtistProfileEdit *edit = [self begin];
                if (!edit) return;
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [self finish:[edit remove]]; });
            }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = header;
    sheet.popoverPresentationController.sourceRect = header.bounds;
    SGPresentDark(sheet);
    [top presentViewController:sheet animated:YES completion:nil];
}
@end

@interface SGArtistProfileBinding : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIView *header, *area, *exclude;
@property (nonatomic, copy) dispatch_block_t refresh;
@property (nonatomic, strong) UILongPressGestureRecognizer *press;
@property (nonatomic, strong) UIAccessibilityCustomAction *action;
@property (nonatomic) BOOL madeAccessible;
@end

@implementation SGArtistProfileBinding
- (void)changed:(NSNotification *)notification {
    NSString *uri = notification.userInfo[@"artist"];
    if (!uri || [uri isEqual:SGArtistIdentity(_header)]) _refresh();
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    UIView *area = _area;
    if (!area.window || ![area isDescendantOfView:gesture.view]) return NO;
    UIView *hit = touch.view;
    if (![hit isDescendantOfView:_header] && ![_header isDescendantOfView:hit] && ![hit isDescendantOfView:area]) return NO;
    for (UIView *v = touch.view; v && v != gesture.view; v = v.superview)
        if (v == _exclude || [v isKindOfClass:UIControl.class]) return NO;
    for (UIView *v = area; v != gesture.view; v = v.superview) {
        if (v.hidden || v.alpha <= 0) return NO;
        if ((v == area || v.clipsToBounds) && !CGRectContainsPoint(v.bounds, [touch locationInView:v])) return NO;
    }
    return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return [other isKindOfClass:UIPanGestureRecognizer.class];
}
- (SGArtistPicker *)picker {
    SGArtistPicker *picker = [SGArtistPicker new];
    picker.header = _header;
    picker.uri = SGArtistIdentity(_header);
    picker.account = SGAccountScope.current;
    return picker.uri && picker.account ? picker : nil;
}
- (BOOL)edit:(UIAccessibilityCustomAction *)action {
    SGArtistPicker *picker = [self picker];
    [picker show];
    return picker != nil;
}
- (void)hold:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) [self edit:nil];
}
- (void)detach {
    [_press.view removeGestureRecognizer:_press];
    NSMutableArray *actions = [_area.accessibilityCustomActions mutableCopy];
    [actions removeObject:_action];
    _area.accessibilityCustomActions = actions;
    if (_madeAccessible) _area.isAccessibilityElement = NO;
    _madeAccessible = NO;
}
- (void)dealloc { [self detach]; }
@end

void SGArtistProfileBind(UIView *header, UIView *area, UIView *host, UIView *exclude, dispatch_block_t refresh) {
    SGArtistProfileBinding *binding = objc_getAssociatedObject(header, &bindingKey);
    if (!refresh) {
        objc_setAssociatedObject(header, &bindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!binding) {
        binding = [SGArtistProfileBinding new];
        binding.header = header;
        binding.press = [[UILongPressGestureRecognizer alloc] initWithTarget:binding action:@selector(hold:)];
        binding.press.cancelsTouchesInView = NO;
        binding.press.delegate = binding;
        binding.action = [[UIAccessibilityCustomAction alloc] initWithName:editTitle() target:binding selector:@selector(edit:)];
        for (NSString *name in @[SGAccountDidChange, SGArtistProfileDidChange])
            [NSNotificationCenter.defaultCenter addObserver:binding selector:@selector(changed:) name:name object:nil];
        objc_setAssociatedObject(header, &bindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    binding.refresh = refresh;
    binding.exclude = exclude;
    BOOL enabled = area && host && header.window && SGAccountScope.current && SGArtistIdentity(header);
    if (!enabled || binding.area != area || binding.press.view != host) {
        [binding detach];
        binding.area = enabled ? area : nil;
        if (enabled) {
            [host addGestureRecognizer:binding.press];
            binding.madeAccessible = !area.isAccessibilityElement;
            area.isAccessibilityElement = YES;
            area.accessibilityCustomActions = [(area.accessibilityCustomActions ?: @[]) arrayByAddingObject:binding.action];
        }
    }
}

static SGArtistPicker *pending;
static CFTimeInterval marked;
void SGArtistProfileMarkSource(UIView *source) {
    pending = nil;
    for (UIView *v = source; v; v = v.superview) {
        SGArtistProfileBinding *binding = objc_getAssociatedObject(v, &bindingKey);
        if (!binding) continue;
        pending = [binding picker];
        marked = CACurrentMediaTime();
        return;
    }
}

@interface SGArtistProfileRow : UIControl
@property (nonatomic, weak) UIViewController *menu;
@property (nonatomic, strong) SGArtistPicker *picker;
@end
@implementation SGArtistProfileRow
- (void)open {
    SGArtistPicker *picker = _picker;
    UIViewController *menu = _menu;
    if (menu.presentingViewController) [menu dismissViewControllerAnimated:YES completion:^{ [picker show]; }];
    else [picker show];
}
@end

void SGArtistProfileInstall(UIViewController *menu) {
    id seen = objc_getAssociatedObject(menu, &rowKey);
    if (!seen) {
        SGArtistPicker *picker = pending;
        pending = nil;
        if (!picker || CACurrentMediaTime() - marked > 1.5 || ![picker current]) {
            objc_setAssociatedObject(menu, &rowKey, NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }
        SGArtistProfileRow *row = [SGArtistProfileRow new];
        row.menu = menu;
        row.picker = picker;
        row.isAccessibilityElement = YES;
        row.accessibilityTraits = UIAccessibilityTraitButton;
        row.accessibilityLabel = editTitle();
        row.accessibilityIdentifier = SGArtistProfileRowIdentifier;
        UILabel *label = [UILabel new];
        label.text = editTitle();
        label.textColor = UIColor.whiteColor;
        label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        label.numberOfLines = 0;
        [row addSubview:label];
        [row addTarget:row action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(menu, &rowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        seen = row;
    }
    if (seen == NSNull.null) return;
    SGArtistProfileRow *row = seen;
    UITableView *table = SGTableIn(menu.viewIfLoaded, 6);
    if (![row.picker current]) {
        if (table.tableFooterView == row) table.tableFooterView = nil;
        return;
    }
    CGFloat width = table.bounds.size.width;
    if (width <= 0 || (table.tableFooterView != row && table.tableFooterView.bounds.size.height > 0)) return;
    UIView *label = row.subviews.firstObject;
    CGFloat height = MAX(56, [label sizeThatFits:CGSizeMake(width - 32, CGFLOAT_MAX)].height + 24);
    if (table.tableFooterView == row && CGSizeEqualToSize(row.bounds.size, CGSizeMake(width, height))) return;
    row.frame = CGRectMake(0, 0, width, height);
    label.frame = CGRectInset(row.bounds, 16, 0);
    table.tableFooterView = row;
    [table invalidateIntrinsicContentSize];
}
