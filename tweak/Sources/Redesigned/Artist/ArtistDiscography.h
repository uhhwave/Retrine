#import <UIKit/UIKit.h>

@interface SGRArtistDiscography : UIView
@property (nonatomic, readonly) NSString *artist;
@property (nonatomic, readonly) NSSet<NSString *> *required;
@property (nonatomic, readonly) NSSet<NSString *> *albums;
@property (nonatomic, copy) BOOL (^activateNative)(void);
@property (nonatomic, readonly) CGFloat height;
- (instancetype)initWithArtist:(NSString *)artist rows:(NSArray<NSString *> *)rows finished:(dispatch_block_t)finished;
- (void)filterHidden:(NSDictionary *)hidden;
@end
