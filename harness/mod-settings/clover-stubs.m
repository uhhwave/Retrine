#import "Shared/ShaderPort/SGShaderPort.h"

UIImage *SGCloverTile(void) { return [UIImage systemImageNamed:SGCloverSymbol]; }
NSArray<SGModSection *> *SGShaderPortSections(void) { return @[]; }
BOOL SGShaderPortOn(void) { return NO; }
BOOL SGShaderPortLockOverride(void) { return NO; }
