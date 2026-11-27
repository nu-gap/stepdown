#ifndef STEP_DOWN_IMAGE_LOADER_H
#define STEP_DOWN_IMAGE_LOADER_H

#import "MarkdownRenderer.h"

extern NSString * const StepDownImageDidLoadNotification;

/* Call from the main thread. Remote images return nil while loading. */
@interface StepDownImageLoader : NSObject

+ (NSImage *)imageForURL:(NSURL *)url;

@end

#endif
