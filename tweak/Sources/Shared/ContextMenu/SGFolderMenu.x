#import "SGFolderMenu.h"
#import "SGMenuPageURI.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/ArtworkManager/SGFolderCovers.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface SGFolderSubject : NSObject
@property (nonatomic, readonly) NSString *uri, *title;
+ (instancetype)header:(UIViewController *)controller pageURI:(NSString *)uri;
+ (instancetype)sheet:(UIViewController *)sheet;
@end

static NSString *editTitle(void) {
    return SGL(@"folder.cover.edit", @"Edit folder cover");
}

static char pickerKey, rowKey;

@interface SGFolderPicker : NSObject <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) SGFolderSubject *subject;
@end

@implementation SGFolderPicker
- (void)finish:(SGFolderEditResult)result {
    if (result == SGFolderEditFailed) dispatch_async(dispatch_get_main_queue(), ^{
        SGPresentInformation(SGTopController(), editTitle(),
            SGL(@"folder.cover.error", @"Couldn’t update the folder cover. Check the photo and available storage."));
    });
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSItemProvider *provider = results.firstObject.itemProvider;
    SGFolderEdit *edit = provider ? [SGFolderEdit begin:_subject.uri] : nil;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!provider) return;
        [provider loadFileRepresentationForTypeIdentifier:UTTypeImage.identifier completionHandler:^(NSURL *url, NSError *error) {
            [self finish:[edit save:url title:self.subject.title]];
        }];
    }];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    SGFolderEdit *edit = [SGFolderEdit begin:_subject.uri];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL scoped = [url startAccessingSecurityScopedResource];
        __block SGFolderEditResult result = SGFolderEditFailed;
        NSError *error;
        NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
        [coordinator coordinateReadingItemAtURL:url options:NSFileCoordinatorReadingWithoutChanges error:&error byAccessor:^(NSURL *file) {
            result = [edit save:file title:self.subject.title];
        }];
        if (scoped) [url stopAccessingSecurityScopedResource];
        [self finish:error ? [edit save:nil title:nil] : result];
    });
}
- (void)choose:(BOOL)photos {
    UIViewController *sheet;
    if (photos) {
        PHPickerConfiguration *configuration = [PHPickerConfiguration new];
        configuration.filter = PHPickerFilter.imagesFilter;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        picker.delegate = self;
        sheet = picker;
    } else {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage] asCopy:NO];
        picker.delegate = self;
        sheet = picker;
    }
    objc_setAssociatedObject(sheet, &pickerKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGPresentDark(sheet);
    [SGTopController() presentViewController:sheet animated:YES completion:nil];
}
- (void)show {
    UIViewController *owner = SGTopController();
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:editTitle() message:_subject.title
        preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"settings.artist.logo.photos", @"Choose from Photos")
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { [self choose:YES]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"settings.artist.logo.files", @"Choose from Files")
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { [self choose:NO]; }]];
    if ([SGFolderCovers titles][_subject.uri]) {
        [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.remove", @"Remove") style:UIAlertActionStyleDestructive
            handler:^(UIAlertAction *action) {
                SGFolderEdit *edit = [SGFolderEdit begin:self.subject.uri];
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                    [self finish:[edit remove]];
                });
            }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = owner.view;
    sheet.popoverPresentationController.sourceRect = owner.view.bounds;
    SGPresentDark(sheet);
    [owner presentViewController:sheet animated:YES completion:nil];
}
@end

@interface SGFolderMenuRow : UIControl
@property (nonatomic, weak) UIViewController *sheet;
@property (nonatomic, weak) UIView *source;
@property (nonatomic, strong) SGFolderSubject *subject;
@end

@implementation SGFolderMenuRow
- (void)edit {
    SGFolderPicker *picker = [SGFolderPicker new];
    picker.subject = _subject;
    if (_sheet.presentingViewController) [_sheet dismissViewControllerAnimated:YES completion:^{ [picker show]; }];
    else [picker show];
}
@end

// Only an explicit header action can lend a page identity to a sheet. A child row
// opened inside that page must resolve its own subject from the sheet.
static __weak UIView *headerButton;
static SGFolderSubject *headerSubject;

static void captureHeader(UIView *button) {
    for (UIResponder *r = button.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        if ([r isKindOfClass:SGClassOnce(NSClassFromString(@"_TtC22YourLibrary_FolderImpl20FolderViewController"))]) {
            headerButton = button;
            headerSubject = [SGFolderSubject header:(id)r pageURI:SGRPageURI(r, @"spt_pageURI")];
        }
        return;
    }
}

static SGFolderMenuRow *capture(UIViewController *sheet) {
    SGFolderMenuRow *row = objc_getAssociatedObject(sheet, &rowKey);
    if (row) return row;
    SGFolderSubject *subject = headerSubject ?: [SGFolderSubject sheet:sheet];
    if (!subject) return nil;
    row = [SGFolderMenuRow new];
    row.sheet = sheet;
    row.subject = subject;
    if (headerSubject) {
        row.source = headerButton;
        headerSubject = nil;
    }
    row.isAccessibilityElement = YES;
    row.accessibilityLabel = editTitle();
    row.accessibilityTraits = UIAccessibilityTraitButton;
    row.accessibilityIdentifier = SGFolderRowIdentifier;
    UILabel *label = [UILabel new];
    label.text = editTitle();
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    label.numberOfLines = 0;
    [row addSubview:label];
    [row addTarget:row action:@selector(edit) forControlEvents:UIControlEventTouchUpInside];
    objc_setAssociatedObject(sheet, &rowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return row;
}

UIView *SGFolderMenuSource(UIViewController *sheet) {
    SGFolderMenuRow *row = headerSubject ? capture(sheet) : objc_getAssociatedObject(sheet, &rowKey);
    return row.source;
}

void SGFolderMenuInstall(UIViewController *sheet) {
    SGFolderMenuRow *row = capture(sheet);
    if (!row) return;
    UITableView *table = SGTableIn(sheet.viewIfLoaded, 6);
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

%hook UIControl
- (void)sendAction:(SEL)selector to:(id)target forEvent:(UIEvent *)event {
    BOOL header = [self.accessibilityIdentifier isEqual:SGFolderHeaderIdentifier];
    if (header) captureHeader(self);
    %orig;
    if (header) headerSubject = nil;
}
- (void)sendAction:(UIAction *)action {
    BOOL header = [self.accessibilityIdentifier isEqual:SGFolderHeaderIdentifier];
    if (header) captureHeader(self);
    %orig;
    if (header) headerSubject = nil;
}
%end

%hook _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewWillAppear:(BOOL)animated {
    SGFolderMenuInstall((UIViewController *)self);
    %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    SGFolderMenuInstall((UIViewController *)self);
}
%end
