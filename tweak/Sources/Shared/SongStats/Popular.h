#import "SongRow.h"
#import "Core/SGViewTree.h"
#import "SongStats.h"

typedef struct {
    NSInteger rank;
    BOOL more, less;
} SGPopularSong;

static inline SGPopularSong SGPopularSongIn(UIView *content) {
    SGPopularSong song = {0};
    song.rank = [NSClassFromString(@"SGSongRow") popularRank:content more:&song.more less:&song.less];
    return song;
}

static inline UIView *SGPopularButton(UICollectionViewCell *cell) {
    static char key;
    return SGFindIdentifier(cell.contentView, @"Components.UI.ListSectionFooter.Button", &key);
}

static inline BOOL SGPopularShouldCollapse(UICollectionViewCell *cell, SGPopularSong song, NSInteger limit) {
    return limit && (song.rank > limit || (song.less && SGPopularButton(cell)));
}

void SGPopularFit(UICollectionViewCell *cell, SGPopularSong song, NSInteger limit, UICollectionViewLayoutAttributes *attributes);
void SGPopularLayout(UICollectionViewCell *cell, SGPopularSong song, NSInteger limit, BOOL hideCounts);
void SGPopularReset(UICollectionViewCell *cell);
