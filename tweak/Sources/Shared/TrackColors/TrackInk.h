#import <UIKit/UIKit.h>

void SGSetPlayingInk(UILabel *title, UIColor *color);
void SGSetStreamArtistInk(UILabel *line, UILabel *artist, NSUInteger prefixLength);
void SGSetTrackInk(UIView *cell, UILabel *title, UIColor *titleInk, UILabel *artist, UIColor *artistInk);
void SGClearTrackInk(UIView *cell);
