#import "StepDownLinkOpener.h"

#ifndef RELEASE
#define RELEASE(object) [(object) release]
#define DEALLOC [super dealloc]
#endif

static NSString * const BrowserPreference = @"PreferLinuxDefaultBrowser";

@implementation StepDownLinkOpener

+ (void)initialize
{
    if (self == [StepDownLinkOpener class]) {
        [[NSUserDefaults standardUserDefaults] registerDefaults:
            [NSDictionary dictionaryWithObject:[NSNumber numberWithBool:YES]
                forKey:BrowserPreference]];
    }
}

+ (StepDownLinkOpener *)sharedOpener
{
    static StepDownLinkOpener *opener = nil;

    if (opener == nil) {
        opener = [[StepDownLinkOpener alloc] init];
    }
    return opener;
}

+ (BOOL)prefersLinuxBrowser
{
    return [[NSUserDefaults standardUserDefaults]
        boolForKey:BrowserPreference];
}

+ (void)setPrefersLinuxBrowser:(BOOL)preferred
{
    [[NSUserDefaults standardUserDefaults] setBool:preferred
        forKey:BrowserPreference];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (id)init
{
    self = [super init];
    if (self != nil) {
        browserTasks = [[NSMutableSet alloc] init];
        [[NSNotificationCenter defaultCenter] addObserver:self
            selector:@selector(browserTaskFinished:)
            name:NSTaskDidTerminateNotification object:nil];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    RELEASE(browserTasks);
    DEALLOC;
}

- (void)openWithWorkspace:(NSURL *)url
{
    if (![[NSWorkspace sharedWorkspace] openURL:url]) {
        NSBeep();
    }
}

- (NSString *)browserToolPath
{
#ifdef __linux__
    return [NSTask launchPathForTool:@"xdg-open"];
#else
    return nil;
#endif
}

- (void)browserTaskFinished:(NSNotification *)notification
{
    NSTask *task;
    NSURL *url;

    task = [notification object];
    if (![browserTasks containsObject:task]) {
        return;
    }
    url = [NSURL URLWithString:[[task arguments] objectAtIndex:0]];
    if ([task terminationStatus] != 0) {
        [self openWithWorkspace:url];
    }
    [browserTasks removeObject:task];
}

- (void)openURL:(NSURL *)url
{
#ifdef __linux__
    NSString *scheme;
    NSString *tool;
    NSTask *task;

    scheme = [[url scheme] lowercaseString];
    if ([[self class] prefersLinuxBrowser] &&
        ([scheme isEqual:@"http"] || [scheme isEqual:@"https"])) {
        tool = [self browserToolPath];
        if (tool != nil) {
            task = [[NSTask alloc] init];
            [task setLaunchPath:tool];
            [task setArguments:[NSArray arrayWithObject:[url absoluteString]]];
            [browserTasks addObject:task];
            @try {
                /* Pass the URL as one argument, without a shell or UI wait. */
                [task launch];
                RELEASE(task);
                return;
            }
            @catch (NSException *exception) {
                [browserTasks removeObject:task];
                RELEASE(task);
            }
        }
    }
#endif
    [self openWithWorkspace:url];
}

@end
