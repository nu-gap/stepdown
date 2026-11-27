#ifndef STEP_DOWN_LINK_OPENER_H
#define STEP_DOWN_LINK_OPENER_H

#ifdef __APPLE__
#import <Cocoa/Cocoa.h>
#else
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#endif

@interface StepDownLinkOpener : NSObject
{
    NSMutableSet *browserTasks;
}

+ (StepDownLinkOpener *)sharedOpener;
+ (BOOL)prefersLinuxBrowser;
+ (void)setPrefersLinuxBrowser:(BOOL)preferred;
- (void)openURL:(NSURL *)url;

@end

#endif
