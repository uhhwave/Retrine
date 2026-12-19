#import <UIKit/UIKit.h>
#import "ArtistList.h"

@interface SGArtistControls : UIView <UITextFieldDelegate>
@property (nonatomic, readonly) SGArtistList *list;
@property (nonatomic, readonly) UISearchTextField *field;
@property (nonatomic, readonly) UIButton *sort;
- (instancetype)initWithList:(SGArtistList *)list changed:(dispatch_block_t)changed;
- (void)installOnTable:(UITableView *)table page:(UIView *)page;
- (void)position;
- (void)detach;
@end

SGArtistControls *SGArtistSearch(UITableView *table);
