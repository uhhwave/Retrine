#import <Foundation/Foundation.h>

@interface SGPin : NSObject
@property (nonatomic, copy) NSString *uri, *name;
@end

typedef NS_ENUM(NSInteger, SGPinList) {
    SGPinListOther,
    SGPinListFiltered,
    SGPinListWhole,
};

SGPinList SGPinListOf(NSData *request);
NSArray<NSString *> *SGPinOrderOf(NSArray<NSString *> *stored, NSArray<NSString *> *current);
NSArray<NSString *> *SGPinOrderMoved(NSArray<NSString *> *order, NSArray<NSString *> *shown, NSString *uri);
NSData *SGPinOrderAnswer(NSData *answer, NSArray<NSString *> *stored, NSArray<SGPin *> **pins, BOOL *whole);
