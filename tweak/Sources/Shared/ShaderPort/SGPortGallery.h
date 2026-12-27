#import "SGShaderPort.h"
#import "Settings/SGModPage.h"

extern NSString *const SGPortGalleryFilterAll;
extern NSString *const SGPortGalleryFilterFavorites;
extern NSString *const SGPortGalleryFilterRecent;
extern NSString *const SGPortGalleryFilterBuiltIn;
extern NSString *const SGPortGalleryFilterImported;
extern NSString *const SGPortGalleryFilterAudio;
extern NSString *const SGPortGalleryFilterTouch;
extern NSString *const SGPortGalleryFilterTilt;
extern NSString *const SGPortGalleryFilterHDR;

// Local gallery persistence (UserDefaults under spotifyglass.shaderport.*).
NSArray<NSString *> *SGPortGalleryFavorites(void);
BOOL SGPortGalleryIsFavorite(NSString *identifier);
void SGPortGallerySetFavorite(NSString *identifier, BOOL favorite);
BOOL SGPortGalleryToggleFavorite(NSString *identifier);

NSArray<NSDictionary *> *SGPortGalleryCollections(void);
NSString *SGPortGalleryCreateCollection(NSString *name);
BOOL SGPortGalleryRenameCollection(NSString *collectionID, NSString *newName);
BOOL SGPortGalleryDeleteCollection(NSString *collectionID);
BOOL SGPortGalleryToggleShaderInCollection(NSString *shaderID, NSString *collectionID);
BOOL SGPortGalleryCollectionContainsShader(NSString *collectionID, NSString *shaderID);

NSArray<NSString *> *SGPortGalleryRecents(void);
void SGPortGalleryRecordRecent(NSString *identifier);

NSArray<NSString *> *SGPortShaderCapabilities(SGPortShader *shader);
NSArray<SGPortShader *> *SGPortGalleryFilterShaders(NSArray<SGPortShader *> *shaders,
                                                    NSString *filterKey,
                                                    NSString *collectionID,
                                                    NSString *searchQuery);

@interface SGCloverPicker : SGModPage
@property (nonatomic) SGShaderPortSpot spot;
@property (nonatomic, strong) UIView *headerPreview;
@property (nonatomic, copy) dispatch_block_t reloadShaders;
@property (nonatomic, copy) UIViewController *(^openParameters)(void);
@property (nonatomic, copy) dispatch_block_t triggerImport;
@property (nonatomic, copy) NSString *activeFilter;
@property (nonatomic, copy) NSString *activeCollectionID;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, readonly) NSArray<SGPortShader *> *displayedShaders;
- (void)reloadGallery;
@end
