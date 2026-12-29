#import <Foundation/Foundation.h>

#define SGRKeyTheme @"spotifyglass.redesign.theme"
#define SGRThemeDark @"dark"
#define SGRThemeLight @"light"
#define SGRThemeArtwork @"artwork"
#define SGRThemeAutomatic @"automatic"
#define SGRThemeTemplates @[SGRThemeDark, SGRThemeLight, SGRThemeArtwork]
#define SGRThemeRoles @[@"canvas", @"card", @"primary", @"secondary", @"accent", @"glass"]
#define SGRThemePages @[@"home", @"library", @"detail", @"player"]
enum { SGRThemeLimit = 16, SGRThemeNameLimit = 40 };

BOOL SGRThemeValidName(NSString *name);
BOOL SGRThemeValid(id document);
NSDictionary *SGRThemeDocument(void);
NSDictionary *SGRThemePreset(NSString *identifier);
BOOL SGRThemeSelect(NSString *identifier);
BOOL SGRThemeSetChoice(NSString *appearance, NSString *identifier);
NSString *SGRThemeDuplicate(NSString *identifier, NSString *name);
BOOL SGRThemeRename(NSString *identifier, NSString *name);
BOOL SGRThemeDelete(NSString *identifier);
BOOL SGRThemeSetColor(NSString *identifier, NSString *page, NSString *role, NSNumber *rgb);
BOOL SGRThemeReset(NSString *identifier, NSString *page);
extern NSNotificationName const SGRThemeStored;
#define SGRThemeMetadataOnlyKey @"spotifyglass.redesign.theme.metadataOnly"
