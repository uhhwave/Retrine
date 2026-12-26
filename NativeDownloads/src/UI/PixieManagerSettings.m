#import "Localization.h"
#import "NativeAdmission.h"
#import "TargetProfile.h"
#import "DownloadCompatibility.h"
#import "OfflineDevices.h"
#import "TrackExport.h"
#import "OfflineLibraryUI.h"
#import "OfflineLibraryCatalog.h"
#import "OfflineBackup.h"
#import "NativeDownloadQuality.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import "AudioProbeUI.h"
#import "Diagnostics.h"
#import "DiagnosticTrace.h"
#import "TrackJournal.h"
#import "TrackDownload.h"
#import "GitHubIcon.h"
#import "PixiePageNavigation.h"
#import "PixiePageController.h"
#import "RetrineLook.h"
#include <math.h>

static NSString *const SAPUIChanged=@"SAPDownloadSettingsChanged";
static const void *SAPAttachmentKey=&SAPAttachmentKey;
static void *SAPContentSizeContext=&SAPContentSizeContext;
static void (*originalSettingsLoad)(id,SEL);
static void (*originalSettingsLayout)(id,SEL);
static void *(*originalModPageInit)(void *,SEL,id,id,id,id);
static BOOL settingsInstalled;
static NSString *settingsInstallStatus=@"not_attempted";
NSDictionary *SAPDownloadSettingsInstallReport(void) {
    return @{@"installed":@(settingsInstalled),@"status":settingsInstallStatus};
}

// Resolve Spotify's bottom chrome once per page. Layout callbacks only read
// the cached views' current geometry; there is no timer or playback hook.
@interface SAPBottomChrome : NSObject
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic,strong) NSHashTable<UIView *> *views;
- (CGFloat)coveredBottomOfScroll:(UIScrollView *)scroll;
@end
@implementation SAPBottomChrome
- (void)collect:(UIViewController *)controller depth:(unsigned)depth {
    if(depth>20 || !controller)return;
    NSString *name=NSStringFromClass(controller.class);
    if([name isEqual:@"NowPlaying_BarImpl.NowPlayingBarContainerViewController"] ||
       [name isEqual:@"NowPlaying_BarImpl.NowPlayingBarViewController"] ||
       [name isEqual:@"_TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController"] ||
       [name isEqual:@"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController"])
        if(controller.isViewLoaded)[self.views addObject:controller.view];
    if([controller isKindOfClass:UITabBarController.class])
        [self.views addObject:((UITabBarController *)controller).tabBar];
    if([name isEqual:@"NavigationUI_TabBarImpl.TabBarContainerImpl"] ||
       [name isEqual:@"_TtC23NavigationUI_TabBarImpl19TabBarContainerImpl"]) {
        SEL selector=NSSelectorFromString(@"tabBarView");
        if([controller respondsToSelector:selector]) {
            id bar=((id(*)(id,SEL))objc_msgSend)(controller,selector);
            if([bar isKindOfClass:UIView.class])[self.views addObject:bar];
        }
    }
    for(UIViewController *child in controller.childViewControllers)[self collect:child depth:depth+1];
}
- (CGFloat)coveredBottomOfScroll:(UIScrollView *)scroll {
    UIWindow *window=scroll.window;if(!window)return 0;
    if(self.window!=window) {
        self.window=window;self.views=[NSHashTable weakObjectsHashTable];
        [self collect:window.rootViewController depth:0];
    }
    CGRect viewport=[scroll convertRect:scroll.bounds toView:window];
    CGFloat top=CGRectGetMaxY(window.bounds)-window.safeAreaInsets.bottom;
    for(UIView *view in self.views) {
        BOOL visible=view.window==window;
        for(UIView *parent=view;visible && parent;parent=parent.superview)
            if(parent.hidden || parent.alpha<0.01)visible=NO;
        if(!visible)continue;
        CGRect rect=[view convertRect:view.bounds toView:window];
        if(rect.size.width<viewport.size.width*0.5 || rect.size.height<=0 ||
           rect.size.height>window.bounds.size.height*0.45 ||
           CGRectGetMinY(rect)<CGRectGetMidY(window.bounds) ||
           !CGRectIntersectsRect(viewport,rect))continue;
        top=MIN(top,CGRectGetMinY(rect));
    }
    return MAX(0,CGRectGetMaxY(viewport)-top);
}
@end

static CGFloat SAPBottomInset(UIScrollView *scroll,SAPBottomChrome *chrome,CGFloat base) {
    CGFloat automatic=scroll.adjustedContentInset.bottom-scroll.contentInset.bottom;
    return MAX(base,[chrome coveredBottomOfScroll:scroll]+12-automatic);
}

static UIImage *SAPGitHubLogo(void) {
    static UIImage *logo;static dispatch_once_t once;
    dispatch_once(&once,^{logo=[UIImage imageWithData:[NSData dataWithBytesNoCopy:(void *)SAPGitHubIconPNG length:sizeof(SAPGitHubIconPNG) freeWhenDone:NO]];});
    return logo;
}
static UIImage *SAPSettingsIcon(NSString *symbol,UIColor *color,UITraitCollection *traits) {
    static NSCache *cache;static dispatch_once_t once;
    dispatch_once(&once,^{cache=[NSCache new];cache.countLimit=64;});
    UIColor *resolved=[color resolvedColorWithTraitCollection:traits];
    NSString *key=[NSString stringWithFormat:@"%@|%@|%ld|%.2f",symbol,resolved,(long)traits.accessibilityContrast,traits.displayScale];
    UIImage *cached=[cache objectForKey:key];if(cached)return cached;
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat preferredFormat];if(traits.displayScale>0)format.scale=traits.displayScale;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc]initWithSize:CGSizeMake(30,30) format:format];
    UIImage *result=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context){
        UIBezierPath *shape=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,30,30) cornerRadius:8];
        if([symbol isEqual:@"pixie.github"]) {
            [UIColor.whiteColor setFill];[shape fill];
            [SAPGitHubLogo() drawInRect:CGRectMake(3,3,24,24)];return;
        }
        CGContextSaveGState(context.CGContext);[shape addClip];
        NSArray *colors=@[(id)[resolved colorWithAlphaComponent:0.85].CGColor,(id)resolved.CGColor];
        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient=CGGradientCreateWithColors(space,(__bridge CFArrayRef)colors,NULL);
        CGContextDrawLinearGradient(context.CGContext,gradient,CGPointZero,CGPointMake(0,30),0);
        CGGradientRelease(gradient);CGColorSpaceRelease(space);CGContextRestoreGState(context.CGContext);
        UIImage *icon=[[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]]imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        CGSize size=icon.size;[icon drawInRect:CGRectMake((30-size.width)/2,(30-size.height)/2,size.width,size.height)];
    }];
    [cache setObject:result forKey:key];return result;
}
typedef NS_ENUM(NSInteger,SAPRowTap) {SAPRowStays,SAPRowOpensPage,SAPRowLeaves,SAPRowActs,SAPRowErases};

static UIImage *SAPRetrineTile(const SAPRetrine *look,NSString *symbol,UIColor *color) {
    if(![symbol isEqual:@"pixie.github"])return look->SGTileImageTinted(symbol,color);
    UIImage *square=look->SGTileImageTinted(@"",color);CGRect box={CGPointZero,square.size};
    UIImage *tile=[[[UIGraphicsImageRenderer alloc]initWithSize:box.size]imageWithActions:^(UIGraphicsImageRendererContext *context){
        [square drawInRect:box];[SAPGitHubLogo() drawInRect:CGRectInset(box,3,3)];
    }];
    return [tile imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}
static UITableViewCell *SAPSettingsCell(UITableView *table,NSString *title,NSString *subtitle,NSString *symbol,UIColor *color,SAPRowTap tap) {
    const SAPRetrine *look=SAPRetrineLook();
    if(look) {
        UITableViewCell *cell=look->SGDequeueCell(table,@"SAPRetrineRow");
        UIColor *ink=tap==SAPRowErases?look->SGRed():tap==SAPRowActs||tap==SAPRowLeaves?look->SGAccentMark():nil;
        look->SGFillCell(cell,title,subtitle,ink,symbol);
        UIListContentConfiguration *content=(id)cell.contentConfiguration;
        if(symbol)content.image=SAPRetrineTile(look,symbol,color);
        content.textProperties.numberOfLines=0;content.secondaryTextProperties.numberOfLines=0;
        cell.contentConfiguration=content;
        look->SGSeparatorFrom(cell,symbol?*look->SGTileRowInset:content.directionalLayoutMargins.leading);
        if(tap==SAPRowOpensPage)cell.accessoryView=look->SGChevronView();
        if(tap==SAPRowLeaves)cell.accessoryView=look->SGOutsideArrow();
        cell.userInteractionEnabled=YES;
        cell.selectionStyle=tap==SAPRowStays?UITableViewCellSelectionStyleNone:UITableViewCellSelectionStyleDefault;
        cell.accessibilityLabel=title;cell.accessibilityValue=nil;
        cell.accessibilityTraits=tap==SAPRowStays?UIAccessibilityTraitNone:UIAccessibilityTraitButton;
        return cell;
    }
    BOOL chevron=tap==SAPRowOpensPage||tap==SAPRowLeaves;
    UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:@"SAPSettingsRow"];
    if(!cell){cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"SAPSettingsRow"];
        [cell.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:64].active=YES;}
    UIListContentConfiguration *content=[UIListContentConfiguration subtitleCellConfiguration];
    content.text=title;content.secondaryText=subtitle;content.image=SAPSettingsIcon(symbol,color,table.traitCollection);
    content.textProperties.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    content.textProperties.color=UIColor.labelColor;content.textProperties.numberOfLines=0;
    content.secondaryTextProperties.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    content.secondaryTextProperties.color=UIColor.secondaryLabelColor;content.secondaryTextProperties.numberOfLines=0;
    content.imageToTextPadding=14;content.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(12,20,12,20);
    content.imageProperties.reservedLayoutSize=CGSizeMake(30,30);
    cell.contentConfiguration=content;cell.accessoryType=chevron?UITableViewCellAccessoryDisclosureIndicator:UITableViewCellAccessoryNone;
    cell.accessoryView=nil;
    // A read-only mode row may be reused for any action after reloadData.
    cell.userInteractionEnabled=YES;cell.selectionStyle=UITableViewCellSelectionStyleDefault;
    cell.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;cell.accessibilityLabel=title;
    return cell;
}

static void SAPEndWithValue(UITableView *table,UITableViewCell *cell,NSString *value) {
    const SAPRetrine *look=SAPRetrineLook();
    if(!look) {
        UILabel *label=[UILabel new];label.text=value;label.textColor=UIColor.secondaryLabelColor;
        label.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];[label sizeToFit];cell.accessoryView=label;return;
    }
    cell.accessibilityValue=value;
    UILabel *label=look->SGValueLabel(value);
    CGFloat width=table.bounds.size.width-table.layoutMargins.left-table.layoutMargins.right;
    if(!look->SGAccessibilityTextSize() && label.bounds.size.width<=width/2){cell.accessoryView=label;return;}
    UIListContentConfiguration *content=(id)cell.contentConfiguration;
    content.secondaryText=content.secondaryText.length?[NSString stringWithFormat:@"%@\n%@",value,content.secondaryText]:value;
    cell.contentConfiguration=content;
}

@interface SAPSettingsTable : SAPPixiePageController
@property(nonatomic,strong) NSDictionary *snapshot;
@property(nonatomic,strong) id changeObserver;
@property(nonatomic,strong) SAPBottomChrome *bottomChrome;
@property(nonatomic) CGFloat baseBottom,appliedBottom;
- (void)refresh;
@end
@implementation SAPSettingsTable
- (instancetype)init {return [super initWithStyle:UITableViewStyleInsetGrouped];}
- (void)viewDidLoad {
    [super viewDidLoad];
    const SAPRetrine *look=SAPRetrineLook();
    if(look)look->SGPageLoads(self);
    else {
        self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
        self.tableView.backgroundColor=UIColor.blackColor;self.tableView.rowHeight=UITableViewAutomaticDimension;
        self.tableView.estimatedRowHeight=70;self.tableView.separatorInset=UIEdgeInsetsMake(0,64,0,20);
        self.bottomChrome=[SAPBottomChrome new];
        self.baseBottom=self.appliedBottom=self.tableView.contentInset.bottom;
    }
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"] style:UIBarButtonItemStylePlain target:self action:@selector(refresh)];
}
- (void)viewWillLayoutSubviews {[super viewWillLayoutSubviews];const SAPRetrine *look=SAPRetrineLook();if(look)look->SGFitPageColumn(self);}
- (void)viewDidLayoutSubviews {[super viewDidLayoutSubviews];[self updateBottomInset];}
- (void)viewDidAppear:(BOOL)animated {[super viewDidAppear:animated];SAP_TRACE("ui","pixie_page_appeared",0,@{@"title":self.title?:@"",@"controller":NSStringFromClass(self.class)});}
- (void)viewSafeAreaInsetsDidChange {[super viewSafeAreaInsetsDidChange];[self updateBottomInset];}
- (void)updateBottomInset {
    if(!self.tableView.window)return;
    const SAPRetrine *look=SAPRetrineLook();if(look){look->SGInsetForBars(self.tableView);return;}
    UIEdgeInsets inset=self.tableView.contentInset;
    if(fabs(inset.bottom-self.appliedBottom)>0.5)self.baseBottom=inset.bottom;
    self.appliedBottom=SAPBottomInset(self.tableView,self.bottomChrome,self.baseBottom);
    if(fabs(inset.bottom-self.appliedBottom)>0.5) {
        inset.bottom=self.appliedBottom;self.tableView.contentInset=inset;
    }
    UIEdgeInsets indicator=self.tableView.verticalScrollIndicatorInsets;
    indicator.bottom=self.appliedBottom;if(!UIEdgeInsetsEqualToEdgeInsets(indicator,self.tableView.verticalScrollIndicatorInsets))self.tableView.verticalScrollIndicatorInsets=indicator;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];[self refresh];
    const SAPRetrine *look=SAPRetrineLook();if(look)look->SGPageAppears(self);
    __weak typeof(self) weak=self;
    self.changeObserver=[NSNotificationCenter.defaultCenter addObserverForName:SAPUIChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){[weak refresh];}];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];if(self.changeObserver)[NSNotificationCenter.defaultCenter removeObserver:self.changeObserver];self.changeObserver=nil;
    const SAPRetrine *look=SAPRetrineLook();if(look)look->SGPageGoes(self);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if(SAPRetrineLook() && ![previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory])[self.tableView reloadData];
}
- (void)dealloc {if(_changeObserver)[NSNotificationCenter.defaultCenter removeObserver:_changeObserver];}
- (void)refresh {self.snapshot=[SAPSettingsActions snapshot];[self.tableView reloadData];}
- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    const SAPRetrine *look=SAPRetrineLook();NSString *title=look?[self tableView:table titleForHeaderInSection:section]:nil;
    return title.length?look->SGSectionHeader(table,title):nil;
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    const SAPRetrine *look=SAPRetrineLook();if(!look)return UITableViewAutomaticDimension;
    return [self tableView:table titleForHeaderInSection:section].length?look->SGSectionHeaderHeight():*look->SGSectionGap;
}
- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    const SAPRetrine *look=SAPRetrineLook();NSString *note=look?[self tableView:table titleForFooterInSection:section]:nil;
    return note.length?look->SGSectionFooter(table,note):nil;
}
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    const SAPRetrine *look=SAPRetrineLook();if(!look)return UITableViewAutomaticDimension;
    NSString *note=[self tableView:table titleForFooterInSection:section];
    return note.length?look->SGSectionFooterHeight(table,note):CGFLOAT_MIN;
}
- (void)tableView:(UITableView *)table willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        UITableViewHeaderFooterView *header=(id)view;
        header.textLabel.text=[self tableView:table titleForHeaderInSection:section];
        header.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];header.textLabel.textColor=UIColor.secondaryLabelColor;
    }
}
@end

static NSString *SAPObservedValue(id value) {
    if(!value||value==NSNull.null)return SAPL(@"settings.pixie.ui.unavailable",@"Unavailable");
    if([value isKindOfClass:NSNumber.class])return [value stringValue];
    return [value isKindOfClass:NSString.class]&&[value length]?value:SAPL(@"settings.pixie.ui.unavailable",@"Unavailable");
}
static UITableViewCell *SAPPlainSettingsCell(UITableView *table,NSString *label,NSString *value) {
    if(SAPRetrineLook()){UITableViewCell *row=SAPSettingsCell(table,label,nil,nil,nil,SAPRowStays);SAPEndWithValue(table,row,value);return row;}
    UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.textLabel.text=label;cell.textLabel.numberOfLines=0;
    cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.text=value;cell.detailTextLabel.numberOfLines=0;
    cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
    cell.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;cell.selectionStyle=UITableViewCellSelectionStyleNone;
    return cell;
}
@interface SAPDetailsSettings : SAPSettingsTable
@property(nonatomic) NSUInteger detailsGeneration;
@end
@implementation SAPDetailsSettings
- (void)viewDidLoad {[super viewDidLoad];self.title=SAPL(@"settings.pixie.diagnostics.audio",@"Audio diagnostics");self.tableView.separatorInset=UIEdgeInsetsMake(0,20,0,20);}
- (void)refresh {
    NSUInteger expected=++self.detailsGeneration;__weak typeof(self) weak=self;
    [SAPSettingsActions loadDetails:NO completion:^(NSDictionary *value){
        if(weak.detailsGeneration!=expected)return;weak.snapshot=value;[weak.tableView reloadData];
    }];
}
- (void)viewWillDisappear:(BOOL)animated {self.detailsGeneration++;[super viewWillDisappear:animated];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {return 4;}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {return section==0?6:section==1?8:section==2?6:5;}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {return @[SAPL(@"settings.pixie.ui.audio",@"Audio"),SAPL(@"settings.pixie.header.status",@"Status"),SAPL(@"settings.pixie.ui.offline_checks",@"Offline checks"),SAPL(@"settings.pixie.ui.hooks_traces",@"Hooks / traces")][section];}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if(section==0)return SAPDiagnosticsEnabled()?SAPL(@"settings.pixie.diagnostics.observed_only",@"Observed values only. Refresh reads the existing diagnostics snapshot."):SAPL(@"settings.pixie.diagnostics.off_snapshot",@"Diagnostics are off. Collection and polling are stopped. Retained observations may be stale; missing data is unavailable.");
    if(section==1)return SAPL(@"settings.pixie.diagnostics.track_scope",@"Unique tracks by final observed state. This is the retained journal snapshot, not your entire library.");
    if(section==2)return SAPL(@"settings.pixie.diagnostics.native_source",@"Native source: Spotify's in-process offline API. Refresh quotas and licenses in Download compatibility for a new explicit check.");
    return SAPL(@"settings.pixie.diagnostics.send_log_hint",@"Detailed events remain in Send log.");
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    if(index.section==2 && index.row==5)return SAPSettingsCell(table,SAPL(@"settings.pixie.action.verify_current_track",@"Check current track"),SAPL(@"settings.pixie.track.native_status",@"Read this track's native offline status"),@"checkmark.circle.fill",UIColor.systemGreenColor,SAPRowActs);
    NSDictionary *report=self.snapshot[@"report"]?:@{};NSString *label,*value;
    if(index.section==1) {
        NSArray *labels=@[SAPL(@"settings.pixie.ui.downloaded",@"Downloaded"),SAPL(@"settings.pixie.ui.downloading",@"Downloading"),SAPL(@"settings.pixie.ui.waiting",@"Waiting"),SAPL(@"settings.pixie.ui.paused",@"Paused"),SAPL(@"settings.pixie.ui.errors",@"Errors"),SAPL(@"settings.pixie.ui.limit_reached",@"Limit reached"),SAPL(@"settings.pixie.ui.not_downloaded",@"Not downloaded"),SAPL(@"settings.pixie.ui.expired",@"Expired")];
        NSArray *keys=@[@"downloaded",@"downloading",@"waiting",@"awaiting_redownload",@"error",@"waiting_limit_exceeded",@"not_downloaded",@"expired"];
        NSDictionary *counts=report[@"track_journal"][@"state_counts"];
        label=labels[index.row];value=[counts isKindOfClass:NSDictionary.class]?SAPObservedValue(counts[keys[index.row]]?:@0):SAPL(@"settings.pixie.ui.unavailable",@"Unavailable");
    }else if(index.section==0) {
        label=@[SAPL(@"settings.pixie.probe.pcm_confirmed",@"PCM confirmed"),SAPL(@"settings.pixie.diagnostics.callbacks",@"Callbacks"),SAPL(@"settings.pixie.diagnostics.frames",@"Frames"),SAPL(@"settings.pixie.diagnostics.pcm_bytes",@"PCM bytes"),SAPL(@"settings.pixie.diagnostics.format",@"Format"),SAPL(@"settings.pixie.diagnostics.output",@"Output")][index.row];
        if(index.row==4)value=report[@"sample_rate"]&&report[@"channels"]?[NSString stringWithFormat:SAPL(@"settings.pixie.diagnostics.audio_format",@"%@ Hz · %@ ch · %@ bit"),report[@"sample_rate"],report[@"channels"],SAPObservedValue(report[@"bits_per_channel"])]:SAPL(@"settings.pixie.ui.unavailable",@"Unavailable");
        else value=SAPObservedValue(report[@[@"pcm_confirmed",@"callbacks",@"frames",@"pcm_bytes",@"format",@"route"][index.row]]);
    }else if(index.section==2) {
        NSDictionary *check=report[@"compatibility_check"],*sources=check[@"sources"],*license=sources[@"licenses"];
        label=@[SAPL(@"settings.pixie.diagnostics.native_check",@"Native check"),SAPL(@"settings.pixie.diagnostics.free_slots",@"Free device slots"),SAPL(@"settings.pixie.diagnostics.offline_playback",@"Offline playback"),SAPL(@"settings.pixie.diagnostics.track_quota",@"Local track quota"),SAPL(@"settings.pixie.diagnostics.device_read",@"Local device read")][index.row];
        if(index.row==0) {
            NSString *status=check[@"status"];
            double age=NSDate.date.timeIntervalSince1970-[check[@"finished_at"]doubleValue];
            value=check[@"finished_at"]?[NSString stringWithFormat:@"%@ · %@",SAPObservedValue(status),age>90?SAPL(@"settings.pixie.diagnostics.stale",@"stale"):SAPL(@"settings.pixie.diagnostics.recent",@"recent snapshot")]:SAPObservedValue(status);
        }else if(index.row==1)value=[license[@"read_status"]isEqual:@"received"]&&license[@"free_licenses"]&&license[@"max_licenses"]?[NSString stringWithFormat:@"%@ / %@",license[@"free_licenses"],license[@"max_licenses"]]:SAPObservedValue(license[@"read_status"]);
        else if(index.row==2)value=[sources[@"playback"][@"read_status"]isEqual:@"received"]?([sources[@"playback"][@"allowed"]boolValue]?SAPL(@"settings.pixie.ui.allowed",@"Allowed"):SAPL(@"settings.pixie.ui.not_allowed",@"Not allowed")):SAPObservedValue(sources[@"playback"][@"read_status"]);
        else if(index.row==3)value=sources[@"native"][@"current_tracks"]&&sources[@"native"][@"music_limit"]?[NSString stringWithFormat:@"%@ / %@",sources[@"native"][@"current_tracks"],sources[@"native"][@"music_limit"]]:SAPObservedValue(sources[@"native"][@"read_status"]);
        else value=SAPObservedValue(sources[@"local_device"][@"read_status"]);
    }else {
        label=@[SAPL(@"settings.pixie.diagnostics.av_hooks",@"AV hooks"),SAPL(@"settings.pixie.diagnostics.au_calls",@"AU calls"),SAPL(@"settings.pixie.diagnostics.callback_errors",@"Callback errors"),SAPL(@"settings.pixie.diagnostics.trace_active",@"Trace active"),SAPL(@"settings.pixie.diagnostics.trace_run",@"Trace run")][index.row];
        value=index.row<3?SAPObservedValue(report[@[@"objc_hooks",@"au_set_calls",@"callback_errors"][index.row]]):SAPObservedValue(report[@"trace_coverage"][index.row==3?@"active":@"run_id"]);
    }
    return SAPPlainSettingsCell(table,label,value);
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {
    [table deselectRowAtIndexPath:index animated:YES];
    if(index.section==2 && index.row==5)[SAPSettingsActions perform:SAPSettingsVerify];
}

@end

@interface SAPOfflineDevicesSettings : SAPSettingsTable
@property(nonatomic,strong) NSDictionary *plan;
@property(nonatomic,copy) NSArray *enabledDevices;
@property(nonatomic,copy) NSString *readError;
@property(nonatomic) BOOL busy;
@property(nonatomic) NSUInteger refreshGeneration;
@end
@implementation SAPOfflineDevicesSettings
@synthesize plan=_plan;
- (void)setPlan:(NSDictionary *)plan {
    _plan=plan;
    NSMutableArray *enabled=[NSMutableArray array];
    for(NSDictionary *device in plan[@"devices"])
        if([device[@"offline_enabled"]boolValue])[enabled addObject:device];
    self.enabledDevices=enabled;
}
- (void)viewDidLoad {[super viewDidLoad];self.title=SAPL(@"settings.pixie.devices.title",@"Offline devices");self.tableView.separatorInset=UIEdgeInsetsMake(0,20,0,20);}
- (void)refresh {
    if(self.busy)return;self.busy=YES;self.readError=nil;[self.tableView reloadData];
    NSUInteger expected=++self.refreshGeneration;
    SAPPreviewOfflineDeviceSlots(^(NSDictionary *plan,NSString *error){
        if(expected!=self.refreshGeneration)return;self.busy=NO;self.plan=plan;self.readError=error;[self.tableView reloadData];
    });
}
- (NSArray *)devices {return self.enabledDevices?:@[];}
- (BOOL)actionsAllowed {
    double age=NSDate.date.timeIntervalSince1970-[self.plan[@"created_at"]doubleValue];
    return !self.busy&&[self.plan[@"actions_allowed"]boolValue]&&age>=0&&age<=90;
}
- (NSDictionary *)currentDevice {for(NSDictionary *device in self.plan[@"devices"])if([device[@"is_current_device"]boolValue])return device;return nil;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {return 3;}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {return section==0?MAX(1,self.devices.count):section==1?1:3;}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if(section==1) {
        NSDictionary *current=self.currentDevice;
        if(current)return [NSString stringWithFormat:SAPL(@"settings.pixie.devices.current_name",@"%@ (current)"),[current[@"name"]length]?current[@"name"]:SAPL(@"settings.pixie.devices.fallback.device_name",@"Spotify device")];
        return SAPL(@"settings.pixie.devices.current",@"Current device");
    }
    return section==0?SAPL(@"settings.pixie.devices.section",@"Devices"):SAPL(@"settings.pixie.devices.sources",@"Source checks");
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if(section==2) {
        if(self.busy)return SAPL(@"settings.pixie.devices.refreshing",@"Refreshing native and direct sources…");
        double age=NSDate.date.timeIntervalSince1970-[self.plan[@"created_at"]doubleValue];
        if(self.plan&&age>90)return SAPL(@"settings.pixie.devices.stale",@"This snapshot is stale. Refresh before changing registrations.");
        return self.readError?:self.plan[@"detail"]?:SAPL(@"settings.pixie.devices.sources_agree",@"Native and direct source states agree. Each change is sent once and verified by a fresh read.");
    }
    if(section==0)return SAPL(@"settings.pixie.devices.list_hint",@"Only devices with offline access enabled are shown. Swipe left to disable offline access. Cached tracks on that copy may become unavailable.");
    return SAPL(@"settings.pixie.devices.auth_hint",@"Play one track online on this device, then refresh if authentication or the local device identity is unavailable.");
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    if(index.section==2) {
        NSString *value=index.row==0?SAPObservedValue(self.plan[@"native_read_status"]):index.row==1?SAPObservedValue(self.plan[@"direct_read_status"]):self.plan[@"free_licenses"]?[NSString stringWithFormat:@"%@ / %@",self.plan[@"free_licenses"],self.plan[@"max_licenses"]]:SAPL(@"settings.pixie.ui.unavailable",@"Unavailable");
        return SAPPlainSettingsCell(table,@[SAPL(@"settings.pixie.devices.native_source",@"Native source"),SAPL(@"settings.pixie.devices.direct_source",@"Direct source"),[NSString stringWithFormat:SAPL(@"settings.pixie.devices.free_maximum",@"Free / maximum slots (%@)"),self.plan[@"quota_source"]?:SAPDeviceL(@"unavailable")]][index.row],value);
    }
    if(index.section==1) {
        BOOL enable=self.actionsAllowed&&self.currentDevice&&![self.currentDevice[@"offline_enabled"]boolValue];
        NSString *title=self.actionsAllowed&&[self.currentDevice[@"offline_enabled"]boolValue]?SAPL(@"settings.pixie.devices.enabled_here",@"Offline enabled on this device"):SAPL(@"settings.pixie.devices.enable_here",@"Enable offline on this device");
        UITableViewCell *cell=SAPSettingsCell(table,title,self.busy?SAPL(@"settings.pixie.ui.checking",@"Checking…"):self.actionsAllowed&&[self.currentDevice[@"offline_enabled"]boolValue]?SAPDeviceL(@"enabled"):enable?SAPL(@"settings.pixie.devices.uses_slot",@"Uses one available slot"):SAPL(@"settings.pixie.devices.refresh_registration",@"Refresh to confirm the current registration"),@"iphone.badge.play",UIColor.systemBlueColor,enable?SAPRowActs:SAPRowStays);
        cell.userInteractionEnabled=enable;cell.selectionStyle=enable?UITableViewCellSelectionStyleDefault:UITableViewCellSelectionStyleNone;return cell;
    }
    if(!self.devices.count) {
        BOOL unavailable=!self.plan||self.readError;
        return SAPPlainSettingsCell(table,self.busy?SAPL(@"settings.pixie.devices.title",@"Offline devices"):unavailable?SAPL(@"settings.pixie.devices.list_unavailable",@"Device list unavailable"):SAPL(@"settings.pixie.devices.no_enabled",@"No offline-enabled devices"),
            self.busy?SAPL(@"settings.pixie.ui.loading",@"Loading…"):unavailable?SAPL(@"settings.pixie.devices.refresh_list",@"Refresh to read the current list"):SAPL(@"settings.pixie.devices.no_registrations",@"No active offline registrations in this snapshot"));
    }
    NSDictionary *device=self.devices[index.row];NSString *cache=device[@"cache_id"]?:@"";
    NSString *suffix=[cache substringFromIndex:cache.length>8?cache.length-8:0];
    NSString *identifier=device[@"device_id"]?:@"";NSString *deviceSuffix=[identifier substringFromIndex:identifier.length>8?identifier.length-8:0];
    NSString *name=[device[@"name"]length]?device[@"name"]:SAPL(@"settings.pixie.devices.fallback.device_name",@"Spotify device");
    NSString *subtitle=[device[@"registration_status"]isEqual:@"not_registered"]?SAPL(@"settings.pixie.devices.not_listed",@"Not registered (not listed)"):[device[@"offline_enabled"]boolValue]?SAPDeviceL(@"enabled"):SAPDeviceL(@"disabled");
    NSUInteger matchingNames=0,matchingIdentifiers=0;
    for(NSDictionary *candidate in self.devices) {
        NSString *candidateName=[candidate[@"name"]length]?candidate[@"name"]:SAPL(@"settings.pixie.devices.fallback.device_name",@"Spotify device");
        if([candidateName isEqual:name]) {
            matchingNames++;if([candidate[@"device_id"]isEqual:identifier])matchingIdentifiers++;
        }
    }
    if(matchingNames>1)subtitle=[NSString stringWithFormat:SAPL(@"settings.pixie.devices.device_suffix",@"%@ · Device %@"),subtitle,deviceSuffix];
    if(matchingIdentifiers>1)subtitle=[NSString stringWithFormat:SAPL(@"settings.pixie.devices.cache_suffix",@"%@ · Cache %@"),subtitle,suffix];
    if([device[@"is_current_device"]boolValue])name=[NSString stringWithFormat:SAPL(@"settings.pixie.devices.current_name",@"%@ (current)"),name];
    if(SAPRetrineLook())return SAPSettingsCell(table,name,subtitle,nil,nil,SAPRowStays);
    UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    UIListContentConfiguration *content=[UIListContentConfiguration subtitleCellConfiguration];
    content.text=name;content.secondaryText=subtitle;
    content.textProperties.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    content.secondaryTextProperties.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    content.secondaryTextProperties.color=UIColor.secondaryLabelColor;content.secondaryTextProperties.numberOfLines=0;
    cell.contentConfiguration=content;cell.accessibilityLabel=content.text;
    cell.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;cell.selectionStyle=UITableViewCellSelectionStyleNone;
    return cell;
}
- (void)showResult:(NSString *)title message:(NSString *)message {
    if(!self.view.window)return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SAPL(@"common.ok",@"OK") style:UIAlertActionStyleCancel handler:nil]];SAPPresentAlert(self,alert);
}
- (void)enableCurrent {
    if(!self.actionsAllowed||!self.currentDevice||[self.currentDevice[@"offline_enabled"]boolValue])return;
    self.busy=YES;[self.tableView reloadData];
    SAPEnableOfflineOnCurrentDevice(^(NSDictionary *result,NSString *error){
        self.busy=NO;[self refresh];[self showResult:error?SAPL(@"settings.pixie.devices.enable_unconfirmed",@"Enable not confirmed"):SAPL(@"settings.pixie.alert.offline_confirmed.title",@"Offline registration confirmed") message:error?:SAPL(@"settings.pixie.devices.enabled_confirmed",@"Spotify confirms offline access for this exact device. Audio playback has not been tested.")];
    });
}
- (void)confirmDisable:(NSDictionary *)device {
    if(!self.actionsAllowed)return;
    NSString *cache=device[@"cache_id"],*suffix=[cache substringFromIndex:cache.length>8?cache.length-8:0];
    NSString *identifier=device[@"device_id"];NSString *deviceSuffix=[identifier substringFromIndex:identifier.length>8?identifier.length-8:0];
    UIAlertController *confirm=[UIAlertController alertControllerWithTitle:SAPL(@"settings.pixie.devices.disable_confirm",@"Disable offline access?") message:[NSString stringWithFormat:SAPL(@"settings.pixie.devices.disable_message",@"%@ · Device %@ · Cache %@\n\nCached tracks on this copy may become unavailable offline. The registration and free slot will be verified after the command."),device[@"name"]?:SAPL(@"settings.pixie.devices.fallback.device_name",@"Spotify device"),deviceSuffix,suffix] preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:SAPL(@"common.cancel",@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [confirm addAction:[UIAlertAction actionWithTitle:SAPL(@"settings.pixie.devices.disable",@"Disable offline access") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){
        if(!self.actionsAllowed)return;self.busy=YES;[self.tableView reloadData];
        SAPDisableOfflineDevice(self.plan[@"id"],device[@"selection_token"],^(NSDictionary *result,NSString *error){
            self.busy=NO;[self refresh];[self showResult:error?SAPL(@"settings.pixie.devices.disable_unconfirmed",@"Disable not confirmed"):SAPL(@"settings.pixie.devices.access_disabled",@"Offline access disabled") message:error?:[NSString stringWithFormat:SAPL(@"settings.pixie.devices.free_slots",@"Free device slots: %@ / %@."),result[@"free_licenses"],result[@"max_licenses"]]];
        });
    }]];SAPPresentAlert(self,confirm);
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)index {
    if(index.section!=0||(NSUInteger)index.row>=self.devices.count||!self.actionsAllowed)return nil;
    NSDictionary *device=self.devices[index.row];if([device[@"synthetic_record"]boolValue]||![device[@"offline_enabled"]boolValue])return nil;
    UIContextualAction *action=[UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:SAPL(@"settings.pixie.ui.remove",@"Remove") handler:^(UIContextualAction *action,UIView *view,void (^done)(BOOL)){done(YES);[self confirmDisable:device];}];
    UISwipeActionsConfiguration *configuration=[UISwipeActionsConfiguration configurationWithActions:@[action]];configuration.performsFirstActionWithFullSwipe=NO;return configuration;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {[table deselectRowAtIndexPath:index animated:YES];if(index.section==1)[self enableCurrent];}
@end

// Retrine's PixieLyricsQueue owns both settings pages' scans and downloads.
static Class SAPLyricsBridge(void) {return NSClassFromString(@"SGPixieLyricsBridge");}
static NSDictionary *SAPLyricsSnapshot(void) {
    Class cls=SAPLyricsBridge();SEL selector=NSSelectorFromString(@"settingsSnapshot");
    return [cls respondsToSelector:selector]?((id(*)(id,SEL))objc_msgSend)(cls,selector):@{};
}
// Counts wrap only after a "·" separator, so a label never splits from its number.
static NSString *SAPLyricsCountsText(NSString *text) {
    NSString *glued=[text stringByReplacingOccurrencesOfString:@" " withString:@"\u00a0"];
    return [glued stringByReplacingOccurrencesOfString:@"\u00a0·\u00a0" withString:@"\u00a0· "];
}
@interface SAPLyricsSettings : SAPSettingsTable
@property(nonatomic,strong) NSDictionary *lyrics;
@property(nonatomic,strong) id lyricsObserver;
@property(nonatomic) BOOL scanning,clearing;
@property(nonatomic) NSUInteger scanCompleted,scanTotal;
@property(nonatomic,strong) UIView *progressHeader,*progressPanel;
@property(nonatomic,strong) UILabel *progressTitle,*progressDetail;
@property(nonatomic,strong) UIProgressView *progressBar;
@property(nonatomic,strong) UIButton *progressAction;
@property(nonatomic,strong) NSLayoutConstraint *progressActionHeight;
@property(nonatomic) BOOL updatingProgressPanel,displayedScan,displayedRefresh;
@end
@implementation SAPLyricsSettings
- (void)viewDidLoad {[super viewDidLoad];self.title=SAPL(@"settings.pixie.header.lyrics",@"Lyrics");}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];__weak typeof(self) weak=self;
    self.lyricsObserver=[NSNotificationCenter.defaultCenter addObserverForName:@"EeveeOfflineLyricsSettingsChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){[weak refresh];}];
    Class cls=SAPLyricsBridge();SEL selector=NSSelectorFromString(@"refreshStatistics");
    if([cls respondsToSelector:selector])((void(*)(id,SEL))objc_msgSend)(cls,selector);
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];if(self.lyricsObserver)[NSNotificationCenter.defaultCenter removeObserver:self.lyricsObserver];self.lyricsObserver=nil;
}
- (void)dealloc {if(_lyricsObserver)[NSNotificationCenter.defaultCenter removeObserver:_lyricsObserver];}
- (void)viewDidLayoutSubviews {[super viewDidLayoutSubviews];[self layoutProgressPanel:NO];}
- (void)refresh {
    self.lyrics=SAPLyricsSnapshot();self.scanning=[self.lyrics[@"scan_active"]boolValue];
    self.scanCompleted=[self.lyrics[@"scan_completed"]unsignedIntegerValue];self.scanTotal=[self.lyrics[@"scan_total"]unsignedIntegerValue];
    [self.tableView reloadData];
    [self updateProgressPanel];
}
- (BOOL)busy {return self.scanning || ([self.lyrics[@"batch"][@"active"]boolValue] && ![self.lyrics[@"batch"][@"can_start"]boolValue]);}
// Match Downloaded tracks' active progress panel. Lyrics have only a Cancel action.
- (void)updateProgressPanel {
    if(self.updatingProgressPanel || !self.isViewLoaded)return;
    self.updatingProgressPanel=YES;
    NSDictionary *batch=self.lyrics[@"batch"];
    BOOL refresh=[batch[@"kind"]isEqual:@"refresh"] && !self.scanning;
    if(![self downloadsOn] || (!self.scanning && ![batch[@"active"]boolValue])) {
        if(self.progressHeader && self.tableView.tableHeaderView==self.progressHeader)self.tableView.tableHeaderView=nil;
        self.updatingProgressPanel=NO;return;
    }
    BOOL continuing=self.tableView.tableHeaderView==self.progressHeader && self.displayedScan==self.scanning && self.displayedRefresh==refresh;
    if(!self.progressHeader) {
        self.progressHeader=UIView.new;self.progressHeader.autoresizingMask=UIViewAutoresizingFlexibleWidth;
        self.progressPanel=UIView.new;self.progressPanel.translatesAutoresizingMaskIntoConstraints=NO;
        self.progressTitle=UILabel.new;self.progressTitle.adjustsFontForContentSizeCategory=YES;
        self.progressTitle.numberOfLines=1;self.progressTitle.lineBreakMode=NSLineBreakByTruncatingTail;
        self.progressDetail=UILabel.new;self.progressDetail.adjustsFontForContentSizeCategory=YES;
        self.progressDetail.numberOfLines=2;self.progressDetail.lineBreakMode=NSLineBreakByTruncatingTail;
        for(UILabel *label in @[self.progressTitle,self.progressDetail]) {
            label.translatesAutoresizingMaskIntoConstraints=NO;[label setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        }
        self.progressBar=[[UIProgressView alloc]initWithProgressViewStyle:UIProgressViewStyleDefault];self.progressBar.translatesAutoresizingMaskIntoConstraints=NO;
        SAPStyleProgressPanel(self.progressPanel,self.progressTitle,self.progressDetail,self.progressBar);
        self.progressAction=[UIButton buttonWithType:UIButtonTypeSystem];self.progressAction.translatesAutoresizingMaskIntoConstraints=NO;
        UIButtonConfiguration *button=[UIButtonConfiguration filledButtonConfiguration];button.buttonSize=UIButtonConfigurationSizeSmall;button.baseForegroundColor=UIColor.whiteColor;button.baseBackgroundColor=UIColor.systemGray4Color;button.cornerStyle=UIButtonConfigurationCornerStyleCapsule;
        button.contentInsets=NSDirectionalEdgeInsetsMake(5,10,5,10);button.titleLineBreakMode=NSLineBreakByTruncatingTail;
        button.titleTextAttributesTransformer=^NSDictionary *(NSDictionary *attributes){NSMutableDictionary *result=[attributes mutableCopy];result[NSFontAttributeName]=SAPSubtitleFont(UIFontTextStyleCaption1);return result;};
        self.progressAction.configuration=button;[self.progressAction setTitle:SAPL(@"common.cancel",@"Cancel") forState:UIControlStateNormal];
        [self.progressAction addTarget:self action:@selector(cancelDownload) forControlEvents:UIControlEventTouchUpInside];
        self.progressAction.titleLabel.numberOfLines=1;self.progressAction.titleLabel.adjustsFontSizeToFitWidth=YES;self.progressAction.titleLabel.minimumScaleFactor=0.6;
        self.progressActionHeight=[self.progressAction.heightAnchor constraintEqualToConstant:30];
        [self.progressHeader addSubview:self.progressPanel];
        for(UIView *child in @[self.progressTitle,self.progressDetail,self.progressBar,self.progressAction])[self.progressPanel addSubview:child];
        [NSLayoutConstraint activateConstraints:@[
            [self.progressPanel.leadingAnchor constraintEqualToAnchor:self.progressHeader.layoutMarginsGuide.leadingAnchor],
            [self.progressPanel.trailingAnchor constraintEqualToAnchor:self.progressHeader.layoutMarginsGuide.trailingAnchor],
            [self.progressPanel.topAnchor constraintEqualToAnchor:self.progressHeader.topAnchor constant:8],
            [self.progressPanel.bottomAnchor constraintEqualToAnchor:self.progressHeader.bottomAnchor constant:-8],
            [self.progressAction.topAnchor constraintEqualToAnchor:self.progressPanel.topAnchor constant:10],
            [self.progressAction.trailingAnchor constraintEqualToAnchor:self.progressPanel.trailingAnchor constant:-14],
            [self.progressAction.widthAnchor constraintEqualToConstant:76],self.progressActionHeight,
            [self.progressTitle.leadingAnchor constraintEqualToAnchor:self.progressPanel.leadingAnchor constant:16],
            [self.progressTitle.trailingAnchor constraintEqualToAnchor:self.progressAction.leadingAnchor constant:-12],
            [self.progressTitle.centerYAnchor constraintEqualToAnchor:self.progressAction.centerYAnchor],
            [self.progressDetail.leadingAnchor constraintEqualToAnchor:self.progressPanel.leadingAnchor constant:16],
            [self.progressDetail.trailingAnchor constraintEqualToAnchor:self.progressPanel.trailingAnchor constant:-16],
            [self.progressDetail.topAnchor constraintEqualToAnchor:self.progressAction.bottomAnchor constant:8],
            [self.progressBar.leadingAnchor constraintEqualToAnchor:self.progressPanel.leadingAnchor constant:16],
            [self.progressBar.trailingAnchor constraintEqualToAnchor:self.progressPanel.trailingAnchor constant:-16],
            [self.progressBar.topAnchor constraintEqualToAnchor:self.progressDetail.bottomAnchor constant:10],
            [self.progressBar.heightAnchor constraintEqualToConstant:4],
            [self.progressBar.bottomAnchor constraintEqualToAnchor:self.progressPanel.bottomAnchor constant:-14]]];
    }
    NSUInteger done=self.scanning?self.scanCompleted:[batch[@"completed"]unsignedIntegerValue];
    NSUInteger total=self.scanning?self.scanTotal:[batch[@"total"]unsignedIntegerValue];
    NSString *title=self.scanning?SAPL(@"settings.pixie.lyrics.progress.checking",@"Checking downloads · %lu / %lu"):
        refresh?SAPL(@"settings.pixie.lyrics.progress.updating",@"Updating lyrics · %lu / %lu"):SAPL(@"settings.pixie.lyrics.progress.downloading",@"Downloading lyrics · %lu / %lu");
    self.progressTitle.text=self.scanning && !total ? SAPL(@"settings.pixie.lyrics.checking",@"Checking saved lyrics…")
        : [NSString stringWithFormat:title,(unsigned long)done,(unsigned long)total];
    if(!self.scanning && [batch[@"waiting"]length])self.progressTitle.text=batch[@"waiting"];
    self.progressDetail.text=self.scanning?SAPL(@"settings.pixie.lyrics.progress.preparing",@"Preparing lyrics download…"):
        SAPLyricsCountsText([NSString stringWithFormat:SAPL(@"settings.pixie.lyrics.progress.counts",@"Saved %@ · failed %@ · not found %@"),
            batch[@"saved"]?:@0,batch[@"failed"]?:@0,batch[@"not_found"]?:@0]);
    float fraction=total?MIN(1,(float)done/total):0;
    BOOL animate=continuing && self.progressBar.window!=nil && fraction>self.progressBar.progress && !UIAccessibilityIsReduceMotionEnabled();
    if(!continuing || fraction!=self.progressBar.progress || UIAccessibilityIsReduceMotionEnabled())[self.progressBar setProgress:fraction animated:animate];
    self.displayedScan=self.scanning;
    self.displayedRefresh=refresh;
    [self layoutProgressPanel:YES];self.updatingProgressPanel=NO;
}
- (void)layoutProgressPanel:(BOOL)insert {
    if(!self.progressHeader || (!insert && self.tableView.tableHeaderView!=self.progressHeader))return;
    CGFloat width=self.tableView.bounds.size.width;
    if(width<=0)return;
    UIEdgeInsets margins=self.tableView.layoutMargins;
    UIEdgeInsets headerMargins=UIEdgeInsetsMake(0,MAX(16,margins.left),0,MAX(16,margins.right));
    if(!UIEdgeInsetsEqualToEdgeInsets(headerMargins,self.progressHeader.layoutMargins))self.progressHeader.layoutMargins=headerMargins;
    CGFloat actionHeight=ceil(MAX(30,MAX(self.progressTitle.font.lineHeight,SAPSubtitleFont(UIFontTextStyleCaption1).lineHeight+10)));
    if(fabs(self.progressActionHeight.constant-actionHeight)>.5)self.progressActionHeight.constant=actionHeight;
    CGFloat detailWidth=MAX(1,width-headerMargins.left-headerMargins.right-32);
    if(fabs(self.progressDetail.preferredMaxLayoutWidth-detailWidth)>.5)self.progressDetail.preferredMaxLayoutWidth=detailWidth;
    CGFloat detailHeight=ceil([self.progressDetail sizeThatFits:CGSizeMake(detailWidth,CGFLOAT_MAX)].height);
    CGFloat height=16+10+actionHeight+8+detailHeight+10+4+14;
    CGSize size=CGSizeMake(width,height);BOOL resized=!CGSizeEqualToSize(self.progressHeader.bounds.size,size);
    if(resized)self.progressHeader.frame=(CGRect){CGPointZero,size};
    if(self.tableView.tableHeaderView!=self.progressHeader || resized)self.tableView.tableHeaderView=self.progressHeader;
}
- (void)cancelDownload {
    Class cls=SAPLyricsBridge();SEL selector=NSSelectorFromString(@"cancelDownloads");
    if([cls respondsToSelector:selector])((void(*)(id,SEL))objc_msgSend)(cls,selector);
    [self refresh];
}
// Everything except the switch appears only while lyrics downloading is on.
- (BOOL)downloadsOn {return [self.lyrics[@"enabled"]boolValue];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {return [self downloadsOn]?2:1;}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {return section==0?([self downloadsOn]?2:1):2;}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {return section==0?SAPL(@"settings.pixie.ui.downloading",@"Downloading"):SAPL(@"settings.pixie.lyrics.saved",@"Saved lyrics");}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if(section==1)return SAPL(@"settings.pixie.lyrics.footer.saved",@"Deleting lyrics keeps your music. Removing a downloaded song also removes its saved lyrics.");
    return [NSString stringWithFormat:SAPL(@"settings.pixie.lyrics.footer.source",@"Source: %@. Lyrics are saved with downloaded songs so Spotify's lyrics page and the player show them offline. Turning this off keeps saved lyrics. Songs are asked for one at a time, in the order of your lyrics sources."),self.lyrics[@"source"]?:@"—"];
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    if(index.section==1) {
        if(index.row==0){
            NSUInteger count=[self.lyrics[@"tracks"]unsignedIntegerValue];
            NSString *title=[NSString stringWithFormat:SAPL(@"settings.pixie.lyrics.count",@"Lyrics for %lu songs"),(unsigned long)count];
            UITableViewCell *cell=SAPSettingsCell(table,title,nil,@"music.note.list",UIColor.systemPurpleColor,SAPRowStays);
            SAPEndWithValue(table,cell,[NSByteCountFormatter stringFromByteCount:[self.lyrics[@"bytes"]longLongValue] countStyle:NSByteCountFormatterCountStyleFile]);
            cell.selectionStyle=UITableViewCellSelectionStyleNone;return cell;
        }
        UITableViewCell *cell=SAPSettingsCell(table,SAPL(@"settings.pixie.lyrics.delete",@"Delete saved lyrics"),nil,@"trash.fill",UIColor.systemRedColor,SAPRowErases);
        cell.userInteractionEnabled=!self.clearing;return cell;
    }
    if(index.row==0) {
        NSString *title=SAPL(@"settings.pixie.lyrics.toggle",@"Download lyrics");
        UITableViewCell *cell=SAPSettingsCell(table,title,nil,@"text.quote",UIColor.systemPurpleColor,SAPRowStays);
        UISwitch *toggle=SAPNewSwitch();toggle.on=[self.lyrics[@"enabled"]boolValue];toggle.enabled=SAPLyricsBridge()!=Nil && !self.clearing;toggle.accessibilityLabel=title;
        [toggle addTarget:self action:@selector(enabledChanged:) forControlEvents:UIControlEventValueChanged];cell.accessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;return cell;
    }
    NSString *reason=self.lyrics[@"unavailable_reason"];
    NSString *detail=reason.length?reason:nil;
    BOOL allSaved=[self.lyrics[@"all_saved"]boolValue];
    BOOL checking=!detail.length && [self.lyrics[@"statistics_loading"]boolValue];
    if(![self busy] && checking)detail=SAPL(@"settings.pixie.lyrics.checking",@"Checking saved lyrics…");
    else if(allSaved && ![self.lyrics[@"library_total"]unsignedIntegerValue])
        detail=SAPL(@"settings.pixie.lyrics.no_downloads",@"Spotify reported no downloaded songs");
    else if(![self busy] && [self.lyrics[@"library_known"]boolValue] && !allSaved)
        detail=[NSString stringWithFormat:SAPL(@"settings.pixie.lyrics.missing",@"Missing lyrics for %@ songs"),self.lyrics[@"library_missing"]?:@0];
    NSString *title=allSaved?([self.lyrics[@"library_total"]unsignedIntegerValue]?SAPL(@"settings.pixie.lyrics.all_saved",@"All lyrics are downloaded"):SAPL(@"settings.pixie.lyrics.no_songs",@"No downloaded songs")):SAPL(@"settings.pixie.lyrics.download_missing",@"Download missing lyrics");
    BOOL acts=[self.lyrics[@"enabled"]boolValue]&&[self.lyrics[@"available"]boolValue]&&![self busy]&&!self.clearing&&!checking;
    UITableViewCell *cell=SAPSettingsCell(table,title,detail,allSaved?@"checkmark.circle.fill":@"arrow.down.circle.fill",UIColor.systemGreenColor,acts?SAPRowActs:SAPRowStays);
    cell.userInteractionEnabled=acts;
    if(!cell.userInteractionEnabled)cell.selectionStyle=UITableViewCellSelectionStyleNone;
    return cell;
}
- (void)enabledChanged:(UISwitch *)toggle {
    Class cls=SAPLyricsBridge();SEL selector=NSSelectorFromString(@"setDownloadsEnabled:");
    if([cls respondsToSelector:selector])((void(*)(id,SEL,BOOL))objc_msgSend)(cls,selector,toggle.on);
    [UIView transitionWithView:self.tableView duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{[self refresh];} completion:nil];
}
- (void)showError:(NSString *)error {
    if(!self.viewIfLoaded.window || self.presentedViewController)return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:SAPL(@"settings.pixie.header.lyrics",@"Lyrics") message:error preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SAPL(@"common.ok",@"OK") style:UIAlertActionStyleCancel handler:nil]];SAPPresentAlert(self,alert);
}
- (void)downloadExisting {
    if([self busy] || self.clearing)return;
    Class cls=SAPLyricsBridge();SEL selector=NSSelectorFromString(@"downloadMissing");
    if([cls respondsToSelector:selector])((void(*)(id,SEL))objc_msgSend)(cls,selector);
    [self refresh];
}
- (void)deleteAll {
    if(self.clearing)return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:SAPL(@"settings.pixie.lyrics.delete_confirm.title",@"Delete all saved lyrics?") message:SAPL(@"settings.pixie.lyrics.delete_confirm.message",@"Your music stays. Pending lyrics downloads will stop. You can download lyrics again.") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SAPL(@"common.cancel",@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SAPL(@"settings.pixie.lyrics.delete_confirm.action",@"Delete lyrics") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){
        self.clearing=YES;[self refresh];Class cls=SAPLyricsBridge();SEL selector=NSSelectorFromString(@"deleteSavedLyricsWithCompletion:");
        if([cls respondsToSelector:selector])((void(*)(id,SEL,id))objc_msgSend)(cls,selector,^(NSString *error){self.clearing=NO;[self refresh];if(error)[self showError:error];});
        else {self.clearing=NO;[self refresh];}
    }]];SAPPresentAlert(self,alert);
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {
    [table deselectRowAtIndexPath:index animated:YES];
    if(index.section==1 && index.row==1){[self deleteAll];return;}
    if(index.section==0 && index.row==1){[self downloadExisting];return;}
}
@end

// Quota and license checks, the request mode, offline devices and Pixie's own diagnostics log.
@interface SAPTroubleshootingSettings : SAPSettingsTable
@property(nonatomic) BOOL checkingCompatibility;
@end
@implementation SAPTroubleshootingSettings
- (void)viewDidLoad {[super viewDidLoad];self.title=SAPL(@"settings.pixie.troubleshooting.title",@"Troubleshooting");}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {return 2;}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {return section==0?3:4;}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section==0?SAPL(@"settings.pixie.header.compatibility",@"Download compatibility"):SAPL(@"settings.pixie.diagnostics.title",@"Diagnostics");
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if(section==1)return SAPL(@"settings.pixie.footer.diagnostics",@"Enable Diagnostics for detailed passive events.");
    NSDictionary *mode=self.snapshot[@"key_request_mode"];
    return [NSString stringWithFormat:SAPL(@"settings.pixie.footer.troubleshooting",@"%@\n\nOnly change settings in this menu if downloads are not working."),mode[@"detail"]?:@""];
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    if(index.section==1) {
        NSString *title=@[SAPL(@"settings.pixie.header.diagnostics",@"Diagnostics"),SAPL(@"settings.pixie.diagnostics.audio",@"Audio diagnostics"),SAPL(@"settings.pixie.entry.send_log.title",@"Send log"),SAPL(@"settings.pixie.log.reset",@"Reset log")][index.row];
        NSString *symbol=@[@"slider.horizontal.3",@"waveform.path.ecg",@"square.and.arrow.up",@"trash.fill"][index.row];
        UITableViewCell *cell=SAPSettingsCell(table,title,index.row==3?SAPL(@"settings.pixie.log.reset_detail",@"Clear previous logs and start a fresh history"):nil,symbol,
            index.row==3?UIColor.systemGrayColor:UIColor.systemTealColor,(SAPRowTap[]){SAPRowStays,SAPRowOpensPage,SAPRowActs,SAPRowErases}[index.row]);
        if(index.row==0) {
            UISwitch *toggle=SAPNewSwitch();toggle.on=SAPDiagnosticsEnabled();
            toggle.accessibilityLabel=SAPL(@"settings.pixie.header.diagnostics",@"Diagnostics");toggle.accessibilityIdentifier=@"SpotifyDiagnosticsSwitch";
            [toggle addTarget:self action:@selector(diagnosticsChanged:) forControlEvents:UIControlEventValueChanged];cell.accessoryView=toggle;
        }
        return cell;
    }
    if(index.row==2)return SAPSettingsCell(table,SAPL(@"settings.pixie.devices.title",@"Offline devices"),SAPL(@"settings.pixie.devices.review",@"Review registrations and offline access"),@"externaldrive.badge.person.crop",UIColor.systemOrangeColor,SAPRowOpensPage);
    if(index.row==1)return SAPSettingsCell(table,SAPL(@"settings.pixie.row.refresh_quotas.title",@"Refresh quotas and licenses"),self.checkingCompatibility?SAPL(@"settings.pixie.row.refresh_quotas.checking",@"Checking Spotify's reported state…"):SAPL(@"settings.pixie.row.refresh_quotas.idle",@"Read only · no licenses or downloads are reset"),@"arrow.clockwise",UIColor.systemBlueColor,self.checkingCompatibility?SAPRowStays:SAPRowActs);
    NSDictionary *mode=self.snapshot[@"key_request_mode"];
    NSInteger configured=[mode[@"configured_mode"]integerValue];
    NSNumber *last=mode[@"last_selector_returned_mode"];
    NSString *subtitle=self.checkingCompatibility?SAPL(@"settings.pixie.row.request_mode.checking",@"Checking quotas and licenses…"):([mode[@"configuration_source"]isEqual:@"verified_direct_instruction"]||[mode[@"configuration_source"]isEqual:@"verified_static_trace_argument"])?SAPL(@"settings.pixie.row.request_mode.verified_executable",@"Verified fixed argument in the executable"):
        (last && last.integerValue>=0?[NSString stringWithFormat:SAPL(@"settings.pixie.row.request_mode.last_selector_format",@"Last selector returned %@ · authorization unconfirmed"),last]:SAPL(@"settings.pixie.row.request_mode.no_invocation",@"No selector invocation observed this launch"));
    BOOL restore=[mode[@"restore_zero_supported"]boolValue];
    UITableViewCell *cell=SAPSettingsCell(table,SAPL(@"settings.pixie.row.request_mode.title",@"Configured request mode"),subtitle,@"arrow.triangle.2.circlepath",UIColor.systemOrangeColor,restore?SAPRowActs:SAPRowStays);
    NSString *value=configured<0?@"?":configured==0?@"0":@"1";
    const SAPRetrine *look=SAPRetrineLook();
    if(look)SAPEndWithValue(table,cell,value);
    else {
        UILabel *status=[UILabel new];status.font=[UIFont monospacedDigitSystemFontOfSize:17 weight:UIFontWeightBold];
        status.text=value;[status sizeToFit];cell.accessoryView=status;
    }
    ((UILabel *)cell.accessoryView).textColor=configured==0?SAPAccentColor():configured==1?(look?look->SGRed():UIColor.systemRedColor):SAPSubtitleColor();
    cell.selectionStyle=restore?UITableViewCellSelectionStyleDefault:UITableViewCellSelectionStyleNone;
    cell.userInteractionEnabled=restore;
    return cell;
}
- (void)applyDiagnostics:(BOOL)enabled {
    BOOL before=SAPDiagnosticsEnabled();SAPDiagnosticsSetEnabled(enabled);
    SAP_JOURNAL_ACTION(@"diagnostics_changed",@{@"before":@(before),@"after":@(SAPDiagnosticsEnabled())});[self refresh];
}
- (void)requestDiagnostics:(BOOL)enabled {
    if(enabled==SAPDiagnosticsEnabled() || self.presentedViewController)return;
    if(!enabled){[self applyDiagnostics:NO];return;}
    UIAlertController *confirm=[UIAlertController alertControllerWithTitle:SAPL(@"settings.pixie.confirm",@"Are you sure?") message:SAPL(@"settings.pixie.diagnostics.enable_confirm",@"Enable detailed diagnostics logging?") preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:SAPL(@"player.audio_quality.no",@"No") style:UIAlertActionStyleCancel handler:nil]];
    [confirm addAction:[UIAlertAction actionWithTitle:SAPL(@"player.audio_quality.yes",@"Yes") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){[self applyDiagnostics:YES];}]];
    SAPPresentAlert(self,confirm);
}
- (void)diagnosticsChanged:(UISwitch *)toggle {
    BOOL requested=toggle.on;[toggle setOn:SAPDiagnosticsEnabled() animated:YES];[self requestDiagnostics:requested];
}
- (void)slotMessage:(NSString *)title message:(NSString *)message {
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SAPL(@"common.ok",@"OK") style:UIAlertActionStyleCancel handler:nil]];
    SAPPresentAlert(self,alert);
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {
    [table deselectRowAtIndexPath:index animated:YES];
    SAP_TRACE("ui","pixie_menu_selection",0,@{@"title":self.title?:@"",@"section":@(index.section),@"row":@(index.row)});
    if(index.section==1) {
        if(index.row==0)[self requestDiagnostics:!SAPDiagnosticsEnabled()];
        else if(index.row==1)SAPShowPixiePage(self,[SAPDetailsSettings new]);
        else [SAPSettingsActions perform:index.row==2?SAPSettingsSendLog:SAPSettingsResetJournal];
        return;
    }
    if(self.checkingCompatibility)return;
    if(index.row==2){SAPShowPixiePage(self,[SAPOfflineDevicesSettings new]);return;}
    if(index.row==1) {
        self.checkingCompatibility=YES;[self.tableView reloadData];
        [SAPSettingsActions refreshDownloadCompatibility:^(NSDictionary *result){
            self.checkingCompatibility=NO;[self refresh];
            UIAlertController *status=[UIAlertController alertControllerWithTitle:SAPL(@"settings.pixie.alert.quota_check.title",@"Quota and license check") message:SAPDownloadCompatibilityText(result) preferredStyle:UIAlertControllerStyleAlert];
            [status addAction:[UIAlertAction actionWithTitle:SAPL(@"common.ok",@"OK") style:UIAlertActionStyleCancel handler:nil]];
            SAPPresentAlert(self,status);
        }];return;
    }
    NSDictionary *mode=self.snapshot[@"key_request_mode"];
    if(![mode[@"restore_zero_supported"]boolValue])return;
    UIAlertController *choice=[UIAlertController alertControllerWithTitle:SAPL(@"settings.pixie.alert.restore_mode_0.title",@"Restore mode 0?") message:SAPL(@"settings.pixie.alert.restore_mode_0.message",@"The verified selector was observed returning 1. This action only restores mode 0, after a fresh quota and license check. It does not guarantee that downloading will work.") preferredStyle:UIAlertControllerStyleAlert];
    [choice addAction:[UIAlertAction actionWithTitle:SAPL(@"settings.pixie.alert.restore_mode_0.action",@"Restore mode 0") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
        self.checkingCompatibility=YES;[self.tableView reloadData];
        [SAPSettingsActions setKeyRequestMode:0 completion:^(BOOL changed,NSString *reason){
            self.checkingCompatibility=NO;[self refresh];
            [self slotMessage:changed?SAPL(@"settings.pixie.alert.mode_0_restored.title",@"Mode 0 restored"):SAPL(@"settings.pixie.alert.mode_unchanged.title",@"Mode unchanged") message:reason];
        }];
    }]];
    [choice addAction:[UIAlertAction actionWithTitle:SAPL(@"common.cancel",@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SAPPresentAlert(self,choice);
}
@end

// Topics, in order: download and Offline Backup, export, lyrics, troubleshooting, about. While Offline access is off
// Spotify keeps no downloads, so export is hidden; saved lyrics stay, so their section stays. Offline devices live only
// under Troubleshooting.
typedef NS_ENUM(NSInteger, SAPManagerTopic) {SAPTopicDownload, SAPTopicExport, SAPTopicLyrics, SAPTopicTroubleshooting, SAPTopicAbout};
@interface SAPDownloadsSettings : SAPSettingsTable
@property(nonatomic) BOOL changingBackup;
@property(nonatomic,strong) id accessObserver;
@property(nonatomic) BOOL qualityOffer;
@property(nonatomic,strong) UIView *qualityHeader;
@property(nonatomic,strong) id qualityObserver;
@end
@implementation SAPDownloadsSettings
- (void)viewDidLoad {
    [super viewDidLoad];self.title=SAPL(@"settings.pixie.manager.title",@"Pixie Download Manager");
    [self updateQualityOffer];
    __weak typeof(self) weak=self;
    self.qualityObserver=[NSNotificationCenter.defaultCenter addObserverForName:SAPNativeDownloadQualityOfferDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note){[weak updateQualityOffer];}];
    self.accessObserver=[NSNotificationCenter.defaultCenter addObserverForName:SAPOfflineAccessDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note){[weak refresh];}];
}
- (void)dealloc {
    if(_qualityObserver)[NSNotificationCenter.defaultCenter removeObserver:_qualityObserver];
    if(_accessObserver)[NSNotificationCenter.defaultCenter removeObserver:_accessObserver];
}
- (void)refresh {
    if(SAPOfflineBackupPatched() && !SAPOfflineBackupHidden() && SAPOfflineAccessLastState()==1) {
        __weak typeof(self) weak=self;
        SAPOfflineBackupRefreshCount(^(__unused NSInteger count){[weak.tableView reloadData];});
    }
    [super refresh];
}
- (NSString *)backupDetail {
    NSInteger state=SAPOfflineAccessLastState(),count=SAPOfflineBackupLastCount();
    if(self.changingBackup)return SAPL(@"settings.pixie.backup.changing",@"Changing…");
    if(state<0)return SAPL(@"settings.pixie.backup.no_answer",@"Spotify did not answer");
    if(state==0)return SAPL(@"settings.pixie.backup.off",@"Off");
    if(SAPOfflineBackupHidden())return nil;
    return count<0?SAPL(@"settings.pixie.backup.open",@"Open in Spotify"):[NSString stringWithFormat:SAPL(@"settings.pixie.backup.count",@"%@ cached tracks · open in Spotify"),@(count)];
}
- (void)setBackup:(BOOL)enabled {
    self.changingBackup=YES;[self.tableView reloadData];
    __weak typeof(self) weak=self;
    SAPOfflineAccessSet(enabled,^(BOOL accepted,NSString *error){
        dispatch_async(dispatch_get_main_queue(),^{
            typeof(self) page=weak;if(!page)return;
            page.changingBackup=NO;[page.tableView reloadData];
            if(accepted||page.presentedViewController||!page.viewIfLoaded.window)return;
            UIAlertController *alert=[UIAlertController alertControllerWithTitle:SAPL(@"settings.pixie.backup.title",@"Offline Backup") message:[NSString stringWithFormat:SAPL(@"settings.pixie.backup.unchanged",@"Spotify did not change Offline access. %@"),error?:@""] preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:SAPL(@"common.ok",@"OK") style:UIAlertActionStyleCancel handler:nil]];
            SAPPresentAlert(page,alert);
        });
    });
}
- (void)visibilityChanged:(UISwitch *)toggle {
    BOOL hidden=toggle.on;
    self.changingBackup=YES;[self.tableView reloadData];
    __weak typeof(self) weak=self;
    SAPSetOfflineBackupHidden(hidden,^(BOOL accepted){
        typeof(self) page=weak;if(!page)return;
        page.changingBackup=NO;[page refresh];
        if(accepted||page.presentedViewController||!page.viewIfLoaded.window)return;
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:SAPL(@"settings.pixie.backup.title",@"Offline Backup") message:SAPL(@"settings.pixie.backup.visibility_error",@"Spotify couldn't update Your Library. Try again.") preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SAPL(@"common.ok",@"OK") style:UIAlertActionStyleCancel handler:nil]];
        SAPPresentAlert(page,alert);
    });
}
- (void)backupChanged:(UISwitch *)toggle {
    BOOL requested=toggle.on;[toggle setOn:SAPOfflineAccessLastState()==1 animated:YES];
    if(requested){[self setBackup:YES];return;}
    // Turning Offline access off removes every download, so it is confirmed first, as Spotify's own switch does.
    NSString *title=SAPL(@"settings.pixie.backup.off_confirm.title",@"Turn off offline access?");
    NSString *message=SAPL(@"settings.pixie.backup.off_confirm.message",@"You won't be able to play content when you're offline on this device. All your downloads will be removed.");
    NSString *button=SAPL(@"settings.pixie.backup.off_confirm.action",@"Turn off");
    const SAPRetrine *look=SAPRetrineLook();
    if(look){look->SGAskToErase(title,message,button,^{[self setBackup:NO];});return;}
    UIAlertController *confirm=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:SAPL(@"common.cancel",@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [confirm addAction:[UIAlertAction actionWithTitle:button style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action){[self setBackup:NO];}]];
    [self presentViewController:confirm animated:YES completion:nil];
}
- (void)updateQualityOffer {
    self.qualityOffer=SAPShouldOfferNativeDownloadQuality();[self layoutQualityOffer];
}
- (void)qualityOfferTapped {
    // Persist suppression and remove the header before native navigation starts.
    SAPDismissNativeDownloadQualityOfferAndOpenSettings();
}
- (void)viewDidLayoutSubviews {[super viewDidLayoutSubviews];[self layoutQualityOffer];}
- (void)layoutQualityOffer {
    if(!self.qualityOffer) {
        // Avoid assigning nil to an already empty table header on every layout.
        if(self.qualityHeader && self.tableView.tableHeaderView==self.qualityHeader)self.tableView.tableHeaderView=nil;
        self.qualityHeader=nil;return;
    }
    if(!self.qualityHeader) {
        UIView *header=UIView.new;
        UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
        UIButtonConfiguration *configuration=[UIButtonConfiguration plainButtonConfiguration];
        configuration.title=SAPL(@"settings.pixie.quality.offer",@"Downloads are set to Normal; switch to High in Spotify settings.");
        configuration.baseForegroundColor=SAPAccentColor();
        configuration.contentInsets=NSDirectionalEdgeInsetsMake(12,0,12,0);
        configuration.titleTextAttributesTransformer=^NSDictionary *(NSDictionary *attributes){NSMutableDictionary *result=attributes.mutableCopy;result[NSFontAttributeName]=SAPTitleFont(UIFontTextStyleFootnote);return result;};
        button.configuration=configuration;button.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeading;
        button.titleLabel.numberOfLines=0;button.titleLabel.adjustsFontForContentSizeCategory=YES;
        [button addTarget:self action:@selector(qualityOfferTapped) forControlEvents:UIControlEventTouchUpInside];
        button.translatesAutoresizingMaskIntoConstraints=NO;[header addSubview:button];
        [NSLayoutConstraint activateConstraints:@[[button.leadingAnchor constraintEqualToAnchor:header.layoutMarginsGuide.leadingAnchor],[button.trailingAnchor constraintEqualToAnchor:header.layoutMarginsGuide.trailingAnchor],[button.topAnchor constraintEqualToAnchor:header.topAnchor],[button.bottomAnchor constraintEqualToAnchor:header.bottomAnchor]]];
        self.qualityHeader=header;
    }
    CGFloat width=self.tableView.bounds.size.width;if(width<=0)return;
    self.qualityHeader.directionalLayoutMargins=self.tableView.directionalLayoutMargins;
    CGSize size=[self.qualityHeader systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    CGRect frame=CGRectMake(0,0,width,ceil(size.height));
    BOOL resized=!CGRectEqualToRect(self.qualityHeader.frame,frame);
    if(resized)self.qualityHeader.frame=frame;
    if(self.tableView.tableHeaderView!=self.qualityHeader || resized)self.tableView.tableHeaderView=self.qualityHeader;
}
- (NSArray<NSNumber *> *)topics {
    NSMutableArray *topics=[NSMutableArray arrayWithObject:@(SAPTopicDownload)];
    if(SAPOfflineAccessLastState()!=0)[topics addObject:@(SAPTopicExport)];
    if(SAPLyricsBridge())[topics addObject:@(SAPTopicLyrics)];
    [topics addObjectsFromArray:@[@(SAPTopicTroubleshooting),@(SAPTopicAbout)]];
    return topics;
}
- (SAPManagerTopic)topic:(NSInteger)section {return (SAPManagerTopic)self.topics[section].integerValue;}
- (BOOL)downloadActive {return [self.snapshot[@"download_active"]boolValue];}
// The patched build adds Offline access and Offline Backup visibility after auto-like.
- (NSInteger)likeRow {return [self downloadActive]?3:2;}
- (NSInteger)backupRow {return [self likeRow]+1;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {return self.topics.count;}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    switch([self topic:section]) {
        case SAPTopicDownload:return [self backupRow]+(SAPOfflineBackupPatched()?2:0);
        case SAPTopicLyrics:case SAPTopicTroubleshooting:return 1;
        default:return 2;
    }
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    switch([self topic:section]) {
        case SAPTopicDownload:return SAPOfflineBackupPatched()?SAPL(@"settings.pixie.header.download_backup",@"Download and Offline Backup"):SAPL(@"settings.pixie.header.download",@"Download");
        case SAPTopicExport:return SAPL(@"settings.pixie.ui.export",@"Export");
        case SAPTopicLyrics:return SAPL(@"settings.pixie.header.lyrics",@"Lyrics");
        case SAPTopicTroubleshooting:return nil;
        case SAPTopicAbout:return SAPL(@"settings.pixie.header.about",@"About");
    }
    return nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    switch([self topic:section]) {
        case SAPTopicDownload:{
            NSDictionary *startup=self.snapshot[@"jailbreak_bootstrap"];
            if(startup&&![startup[@"native_patches_ready"]boolValue])return [NSString stringWithFormat:SAPL(@"settings.pixie.footer.init_failed",@"Pixie could not initialize downloads (%@). Supported Spotify: %@. Detected: %@. Menu and logs remain available."),startup[@"reason"],@SAP_SPOTIFY_VERSION,startup[@"detected_spotify_version"]];
            NSString *downloads=SAPL(@"settings.pixie.footer.download_export",@"Downloads stay in Spotify. Audio export creates files you can save to Files or share.");
            if(!SAPOfflineBackupPatched())return downloads;
            return [NSString stringWithFormat:@"%@\n\n%@",downloads,SAPL(@"settings.pixie.footer.backup",@"Hiding Offline Backup removes it from Your Library across devices. Showing it adds it back. Neither changes Offline access or your downloads.")];
        }
        case SAPTopicExport:return SAPL(@"settings.pixie.footer.export",@"Export downloaded Spotify audio to external apps or Files from Pixie or Spotify’s Share as file option. Choose a destination in the share sheet. The selected format applies to future exports.");
        case SAPTopicLyrics:return SAPL(@"settings.pixie.footer.lyrics",@"Download lyrics for downloaded songs and manage the saved lyrics.");
        case SAPTopicTroubleshooting:return nil;
        case SAPTopicAbout:return [NSString stringWithFormat:SAPL(@"settings.pixie.footer.version",@"Spotify %@ · Vitrine-Pixie v1.5."),[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"—"];
    }
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    switch([self topic:index.section]) {
        case SAPTopicDownload:{
            if(index.row==[self backupRow]) {
                NSInteger state=SAPOfflineAccessLastState();NSString *title=SAPL(@"settings.pixie.backup.access",@"Offline access");
                UITableViewCell *cell=SAPSettingsCell(table,title,[self backupDetail],@"clock.arrow.circlepath",UIColor.systemIndigoColor,SAPRowStays);
                UISwitch *toggle=SAPNewSwitch();toggle.on=state==1;toggle.enabled=state>=0&&!self.changingBackup;toggle.accessibilityLabel=title;
                [toggle addTarget:self action:@selector(backupChanged:) forControlEvents:UIControlEventValueChanged];cell.accessoryView=toggle;
                cell.selectionStyle=state==1&&!SAPOfflineBackupHidden()?UITableViewCellSelectionStyleDefault:UITableViewCellSelectionStyleNone;
                return cell;
            }
            if(index.row==[self backupRow]+1) {
                NSString *title=SAPL(@"settings.pixie.backup.hide",@"Hide Offline Backup");
                UITableViewCell *cell=SAPSettingsCell(table,title,nil,@"eye.slash",UIColor.systemIndigoColor,SAPRowStays);
                UISwitch *toggle=SAPNewSwitch();toggle.on=SAPOfflineBackupHidden();toggle.enabled=!self.changingBackup;toggle.accessibilityLabel=title;
                [toggle addTarget:self action:@selector(visibilityChanged:) forControlEvents:UIControlEventValueChanged];
                cell.accessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;
                return cell;
            }
            if(index.row==[self likeRow]) {
                NSString *title=SAPL(@"settings.pixie.auto_like.title",@"Add single-track downloads to Liked Songs");
                UITableViewCell *cell=SAPSettingsCell(table,title,nil,@"heart.fill",UIColor.systemGreenColor,SAPRowStays);
                UISwitch *toggle=SAPNewSwitch();toggle.on=SAPAutoLikeDownloadsEnabled();toggle.accessibilityLabel=title;
                [toggle addTarget:self action:@selector(autoLikeChanged:) forControlEvents:UIControlEventValueChanged];
                cell.accessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;return cell;
            }
            NSArray *titles=@[[self downloadActive]?SAPL(@"settings.pixie.action.track_status",@"Track download status"):SAPL(@"settings.pixie.action.download_current_track",@"Download current track"),SAPL(@"settings.pixie.action.download_current_album",@"Download current track's album"),SAPL(@"settings.pixie.action.cancel_download",@"Cancel download")];
            return SAPSettingsCell(table,titles[index.row],nil,@[@"arrow.down.circle.fill",@"square.stack.fill",@"xmark.circle.fill"][index.row],index.row==2?UIColor.systemOrangeColor:UIColor.systemGreenColor,SAPRowActs);
        }
        case SAPTopicExport:{
            if(index.row==1)return SAPSettingsCell(table,SAPL(@"settings.pixie.library.title",@"Downloaded tracks"),SAPL(@"settings.pixie.library.browse",@"Browse Spotify offline music"),@"music.note.list",UIColor.systemGreenColor,SAPRowOpensPage);
            UITableViewCell *cell=SAPSettingsCell(table,SAPL(@"settings.pixie.export.ogg",@"Use Ogg format"),nil,@"waveform",UIColor.systemBlueColor,SAPRowStays);
            UISwitch *toggle=SAPNewSwitch();toggle.on=[SAPAudioExportFormat()isEqual:@"ogg"];toggle.accessibilityLabel=SAPL(@"settings.pixie.export.ogg",@"Use Ogg format");
            [toggle addTarget:self action:@selector(oggFormatChanged:) forControlEvents:UIControlEventValueChanged];cell.accessoryView=toggle;
            cell.selectionStyle=UITableViewCellSelectionStyleNone;return cell;
        }
        case SAPTopicLyrics:return SAPSettingsCell(table,SAPL(@"settings.pixie.lyrics.row",@"Lyrics downloads"),nil,@"text.quote",UIColor.systemPurpleColor,SAPRowOpensPage);
        case SAPTopicTroubleshooting:return SAPSettingsCell(table,SAPL(@"settings.pixie.troubleshooting.title",@"Troubleshooting"),SAPL(@"settings.pixie.troubleshooting.detail",@"Quotas, offline devices and logs"),@"wrench.and.screwdriver.fill",UIColor.systemGrayColor,SAPRowOpensPage);
        case SAPTopicAbout:
            return SAPSettingsCell(table,index.row==0?@"GitHub":SAPL(@"settings.pixie.row.telegram.title",@"Telegram channel"),index.row==0?@"Glongq/Vitrine-Pixie":@"@glongqforks",
                index.row==0?@"pixie.github":@"paperplane.fill",index.row==0?UIColor.whiteColor:UIColor.systemBlueColor,SAPRowLeaves);
    }
    return [UITableViewCell new];
}
- (void)oggFormatChanged:(UISwitch *)toggle {
    [NSUserDefaults.standardUserDefaults setObject:toggle.on?@"ogg":@"m4a" forKey:@"PixieExportFormat"];
}
- (void)autoLikeChanged:(UISwitch *)toggle {SAPSetAutoLikeDownloadsEnabled(toggle.on);}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {
    [table deselectRowAtIndexPath:index animated:YES];
    SAPManagerTopic topic=[self topic:index.section];
    SAP_TRACE("ui","pixie_menu_selection",0,@{@"title":self.title?:@"",@"section":@(topic),@"row":@(index.row)});
    switch(topic) {
        case SAPTopicAbout:{
            NSURL *url=[NSURL URLWithString:index.row==0?@"https://github.com/Glongq/Vitrine-Pixie":@"https://t.me/glongqforks"];
            [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];return;
        }
        case SAPTopicExport:if(index.row==1)SAPShowOfflineLibrary(self);return;
        case SAPTopicLyrics:SAPShowPixiePage(self,[SAPLyricsSettings new]);return;
        case SAPTopicTroubleshooting:SAPShowPixiePage(self,[SAPTroubleshootingSettings new]);return;
        case SAPTopicDownload:break;
    }
    if(index.row==[self backupRow]) {
        // Spotify's own Offline Backup page is spotify:cached-files; spotify:offline-backup is only its playback context.
        if(SAPOfflineAccessLastState()!=1||SAPOfflineBackupHidden())return;
        BOOL (*openURI)(NSURL *)=dlsym(RTLD_DEFAULT,"SGOpenSpotifyURI");
        UINavigationController *nav=self.navigationController;
        dispatch_block_t openBackup=^{
            if(!openURI || !openURI([NSURL URLWithString:@"spotify:cached-files"]))
                SAP_TRACE("ui","offline_backup_dispatch_unavailable",0,@{});
        };
        if(SAPIsFallbackPageStack(nav)) [nav dismissViewControllerAnimated:YES completion:openBackup];
        else openBackup();
        return;
    }
    if(index.row>=[self likeRow])return;
    const SAPSettingsAction actions[]={SAPSettingsDownload,SAPSettingsDownloadAlbum,SAPSettingsCancelDownload};
    SAPSettingsAction action=actions[index.row];
    [SAPSettingsActions perform:action];
    if(action==SAPSettingsCancelDownload)[self refresh];
}
@end

// Embedded footer is a view/data source, not a child view controller. The
// existing SwiftUI hosting controller retains sole ownership of its view tree.
@interface SAPDownloadsEntry : NSObject <UITableViewDataSource,UITableViewDelegate>
@property(nonatomic,weak) UIViewController *settingsHost;
@property(nonatomic,strong) UITableView *view;
@end
@implementation SAPDownloadsEntry
- (instancetype)init {
    if((self=[super init])) {
        self.view=[[UITableView alloc]initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
        self.view.dataSource=self;self.view.delegate=self;
        self.view.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
        self.view.rowHeight=UITableViewAutomaticDimension;self.view.estimatedRowHeight=76;
        self.view.scrollEnabled=NO;self.view.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
        self.view.backgroundColor=UIColor.clearColor;self.view.accessibilityIdentifier=@"SpotifyTrackDownloadsSection";
    }
    return self;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {return 1;}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {return 1;}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {return SAPL(@"settings.pixie.manager.title",@"Pixie Download Manager");}
- (void)tableView:(UITableView *)table willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        UITableViewHeaderFooterView *header=(id)view;
        header.textLabel.text=SAPL(@"settings.pixie.manager.title",@"Pixie Download Manager");
        header.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        header.textLabel.textColor=UIColor.secondaryLabelColor;
    }
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    return SAPSettingsCell(table,SAPL(@"settings.pixie.entry.manage_downloads.title",@"Manage downloads"),SAPL(@"settings.pixie.entry.manage_downloads.subtitle",@"Current track, mode and download status"),@"arrow.down.circle.fill",UIColor.systemGreenColor,SAPRowOpensPage);
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {
    [table deselectRowAtIndexPath:index animated:YES];
    if(index.row==0)SAPShowPixiePage(self.settingsHost,[SAPDownloadsSettings new]);
}
@end

@interface SAPSettingsAttachment : NSObject
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,weak) UIScrollView *scroll;
@property(nonatomic,strong) SAPDownloadsEntry *entry;
@property(nonatomic,strong) SAPBottomChrome *bottomChrome;
@property(nonatomic) CGFloat baseBottom,appliedBottom;
@property(nonatomic) BOOL observing,updating;
- (void)layout;
@end
@implementation SAPSettingsAttachment
- (void)dealloc {
    if(_observing && _scroll)[_scroll removeObserver:self forKeyPath:@"contentSize" context:SAPContentSizeContext];
}
- (void)layout {
    if(self.updating || !self.scroll || !self.host.view.window)return;
    self.updating=YES;
    UIScrollView *scroll=self.scroll;
    CGFloat height=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody]scaledValueForValue:232];
    if(fabs(scroll.contentInset.bottom-self.appliedBottom)>0.5)self.baseBottom=scroll.contentInset.bottom;
    // Eevee ends its SwiftUI List with a separate, empty Spacer section.
    // Start after the final real footer, before that reserved blank space.
    CGFloat start=scroll.contentSize.height;
    if([scroll isKindOfClass:UICollectionView.class]) {
        UICollectionView *list=(id)scroll;
        for(NSInteger section=list.numberOfSections-1;section>=0;section--) {
            UICollectionViewLayoutAttributes *footer=[list.collectionViewLayout layoutAttributesForSupplementaryViewOfKind:UICollectionElementKindSectionFooter atIndexPath:[NSIndexPath indexPathForItem:0 inSection:section]];
            if(footer && footer.frame.size.height>1){start=CGRectGetMaxY(footer.frame);break;}
        }
    }else if([scroll isKindOfClass:UITableView.class]) {
        UITableView *list=(id)scroll;
        for(NSInteger section=list.numberOfSections-1;section>=0;section--) {
            CGRect footer=[list rectForFooterInSection:section];
            if(footer.size.height>1){start=CGRectGetMaxY(footer);break;}
        }
    }
    CGRect frame=CGRectMake(0,start,scroll.bounds.size.width,height);
    if(!CGRectEqualToRect(self.entry.view.frame,frame))self.entry.view.frame=frame;
    if(self.entry.view.superview!=scroll)[scroll addSubview:self.entry.view];
    if(scroll.subviews.lastObject!=self.entry.view)[scroll bringSubviewToFront:self.entry.view];
    CGFloat extension=MAX(0,start+height-scroll.contentSize.height);
    UIEdgeInsets inset=scroll.contentInset;
    self.appliedBottom=SAPBottomInset(scroll,self.bottomChrome,self.baseBottom)+extension;
    if(fabs(inset.bottom-self.appliedBottom)>0.5){inset.bottom=self.appliedBottom;scroll.contentInset=inset;}
    UIEdgeInsets indicator=scroll.verticalScrollIndicatorInsets;
    indicator.bottom=MAX(self.baseBottom,self.appliedBottom-extension);
    if(!UIEdgeInsetsEqualToEdgeInsets(indicator,scroll.verticalScrollIndicatorInsets))scroll.verticalScrollIndicatorInsets=indicator;
    self.updating=NO;
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if(context!=SAPContentSizeContext){[super observeValueForKeyPath:keyPath ofObject:object change:change context:context];return;}
    if(NSThread.isMainThread)[self layout];else dispatch_async(dispatch_get_main_queue(),^{[self layout];});
}
@end
static UIScrollView *SAPSettingsList(UIView *root,CGFloat width,unsigned depth) {
    if(depth>12)return nil;
    if([root isKindOfClass:UIScrollView.class] && root.bounds.size.width>width*0.65 &&
        ([root isKindOfClass:UITableView.class] || [root isKindOfClass:UICollectionView.class]))return (id)root;
    for(UIView *view in root.subviews){UIScrollView *found=SAPSettingsList(view,width,depth+1);if(found)return found;}
    return nil;
}
static void SAPAttachSettings(UIViewController *host) {
    if(![host.title isEqual:@"EeveeSpotify"])return;
    SAPSettingsAttachment *attachment=objc_getAssociatedObject(host,SAPAttachmentKey);
    if(attachment){[attachment layout];return;}
    UIScrollView *list=SAPSettingsList(host.view,host.view.bounds.size.width,0);if(!list)return;
    attachment=[SAPSettingsAttachment new];attachment.host=host;attachment.scroll=list;
    attachment.bottomChrome=[SAPBottomChrome new];
    attachment.baseBottom=list.contentInset.bottom;attachment.appliedBottom=list.contentInset.bottom;
    SAPDownloadsEntry *entry=[SAPDownloadsEntry new];entry.settingsHost=host;attachment.entry=entry;
    [list addSubview:entry.view];
    objc_setAssociatedObject(host,SAPAttachmentKey,attachment,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [list addObserver:attachment forKeyPath:@"contentSize" options:NSKeyValueObservingOptionNew context:SAPContentSizeContext];attachment.observing=YES;
    [attachment layout];
}
static void SAPSettingsLoaded(id self,SEL selector) {originalSettingsLoad(self,selector);SAPAttachSettings(self);}
static void SAPSettingsLayout(id self,SEL selector) {originalSettingsLayout(self,selector);SAPAttachSettings(self);}
@protocol SAPRetrineRow <NSObject>
@property(nonatomic,copy) NSString *searchIdentifier;
@property(nonatomic,copy) NSString *symbol;
@property(nonatomic,copy) UIViewController *(^page)(void);
@property(nonatomic,copy) NSString *(^value)(void);
@end
@protocol SAPRetrineSection <NSObject>
@property(nonatomic,copy) NSArray<id<SAPRetrineRow>> *rows;
@end

static id<SAPRetrineSection> SAPMoreSection(NSArray<id<SAPRetrineSection>> *sections) {
    for(id<SAPRetrineSection> section in sections) {
        for(id<SAPRetrineRow> row in section.rows) {
            if([row respondsToSelector:@selector(searchIdentifier)]) {
                if([row.searchIdentifier isEqual:@"page.mod"])return section;
            }else if([row.symbol isEqual:@"info.circle"] && row.page && row.value)return section;
        }
    }
    return nil;
}
static void *SAPModPageInit(void *self,SEL selector,NSString *title,NSString *intro,NSArray *sections,NSString *footer) {
    if([title isEqualToString:@"Retrine"] || [title isEqualToString:@"Vitrine"]) {
        id (*pageRow)(NSString *,UIViewController *(^)(void))=dlsym(RTLD_DEFAULT,"SGPageRow");
        id (*identify)(id,NSString *)=dlsym(RTLD_DEFAULT,"SGSearchIdentified");
        id (*keywords)(id,NSString *)=dlsym(RTLD_DEFAULT,"SGSearchKeywords");
        id (*withTile)(id,NSString *,UIColor *)=dlsym(RTLD_DEFAULT,"SGWithTile");
        id<SAPRetrineSection> more=SAPMoreSection(sections);
        if(pageRow && withTile && more) {
            id<SAPRetrineRow> row=pageRow(SAPL(@"settings.pixie.downloads.title",@"Pixie downloads"),^UIViewController *{return [SAPDownloadsSettings new];});
            row=withTile(row,@"arrow.down.circle.fill",UIColor.systemGreenColor);
            row.value=^NSString *{return @"1.5";};
            if(identify)identify(row,@"page.pixie");
            if(keywords)keywords(row,SAPL(@"settings.pixie.downloads.keywords",@"downloads offline files diagnostics send log"));
            more.rows=[more.rows arrayByAddingObject:row];
            SAP_TRACE("ui","pixie_rows_added_to_retrine",0,@{@"added_rows":@1,@"root_title":title});
        }else {
            settingsInstallStatus=more?@"retrine_row_factories_unavailable":@"retrine_more_section_unavailable";
        }
    }
    return originalModPageInit(self,selector,title,intro,sections,footer);
}
void SAPInstallDownloadSettings(void) {
    if(!SAPRuntimeProfileAdmitted())return;
    if(!NSThread.isMainThread){dispatch_async(dispatch_get_main_queue(),^{SAPInstallDownloadSettings();});return;}
    if(settingsInstalled)return;
    Class modPage=NSClassFromString(@"SGModPage");
    SEL init=NSSelectorFromString(@"initWithTitle:intro:sections:footer:");
    Method method=modPage?class_getInstanceMethod(modPage,init):NULL;
    if(method&&method_getNumberOfArguments(method)==6) {
        originalModPageInit=(void *)method_getImplementation(method);
        class_replaceMethod(modPage,init,(IMP)SAPModPageInit,method_getTypeEncoding(method));
        settingsInstalled=YES;settingsInstallStatus=@"retrine_page_hook_installed";return;
    }
        #ifdef SAP_UI_FIXTURE
        Class cls=NSClassFromString(@"SAPFixtureEeveeSettingsViewController");
#else
        Class cls=NSClassFromString(@"EeveeSpotify.EeveeSettingsViewController");
#endif
        if(!cls)cls=NSClassFromString(@"_TtC12EeveeSpotify27EeveeSettingsViewController");
        if(!cls){settingsInstallStatus=modPage?@"retrine_page_signature_unavailable":@"settings_host_not_loaded";return;}
        SEL load=@selector(viewDidLoad),layout=@selector(viewDidLayoutSubviews);
        Method lm=class_getInstanceMethod(cls,load),dm=class_getInstanceMethod(cls,layout);
        if(!lm || !dm || method_getNumberOfArguments(lm)!=2 || method_getNumberOfArguments(dm)!=2){settingsInstallStatus=@"settings_host_signature_mismatch";return;}
        originalSettingsLoad=(void *)method_getImplementation(lm);originalSettingsLayout=(void *)method_getImplementation(dm);
        // Add overrides only to Eevee's existing controller; inherited UIKit methods are not changed.
        class_replaceMethod(cls,load,(IMP)SAPSettingsLoaded,method_getTypeEncoding(lm));
        class_replaceMethod(cls,layout,(IMP)SAPSettingsLayout,method_getTypeEncoding(dm));
        settingsInstalled=YES;settingsInstallStatus=@"settings_host_hook_installed";
}
