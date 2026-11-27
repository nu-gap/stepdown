#import "StepDownImageLoader.h"
#import <curl/curl.h>

#ifndef AUTORELEASE
#define AUTORELEASE(object) [(object) autorelease]
#define RELEASE(object) [(object) release]
#define CREATE_AUTORELEASE_POOL(pool) \
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init]
#endif

NSString * const StepDownImageDidLoadNotification =
    @"StepDownImageDidLoadNotification";

/* Cache and pending requests are accessed only on the main thread. */
static NSMutableDictionary *images;
static NSMutableDictionary *failures;
static NSMutableSet *pending;
static NSOperationQueue *downloads;
static BOOL curlReady;

static size_t StepDownReceiveImage(void *bytes, size_t size, size_t count,
                                  void *context)
{
    NSMutableData *data = (NSMutableData *)context;
    size_t limit = 32 * 1024 * 1024;

    if (size != 0 && count > (limit - [data length]) / size) {
        return 0;
    }
    [data appendBytes:bytes length:size * count];
    return size * count;
}

@interface StepDownImageLoader (Private)

+ (void)download:(NSURL *)url;
+ (void)finish:(NSDictionary *)result;

@end

@implementation StepDownImageLoader

+ (NSImage *)imageForURL:(NSURL *)url
{
    NSString *key;
    NSString *scheme;
    NSDate *failed;
    NSImage *image;
    NSInvocationOperation *operation;

    if (images == nil) {
        images = [[NSMutableDictionary alloc] init];
        failures = [[NSMutableDictionary alloc] init];
        pending = [[NSMutableSet alloc] init];
        downloads = [[NSOperationQueue alloc] init];
        [downloads setMaxConcurrentOperationCount:4];
        curlReady = curl_global_init(CURL_GLOBAL_DEFAULT) == CURLE_OK;
    }
    url = [url absoluteURL];
    key = [url absoluteString];
    if (key == nil) {
        return nil;
    }
    image = [images objectForKey:key];
    if (image != nil || [pending containsObject:key]) {
        return image;
    }
    failed = [failures objectForKey:key];
    if (failed != nil && [failed timeIntervalSinceNow] > -30.0) {
        return nil;
    }
    if ([url isFileURL]) {
        image = AUTORELEASE([[NSImage alloc] initWithContentsOfFile:
            [url path]]);
        if (image != nil && [image isValid]) {
            [images setObject:image forKey:key];
            return image;
        }
        NSLog(@"StepDown: cannot read or decode image %@", [url path]);
        [failures setObject:[NSDate date] forKey:key];
        return nil;
    }
    scheme = [[url scheme] lowercaseString];
    if (![scheme isEqual:@"http"] && ![scheme isEqual:@"https"]) {
        NSLog(@"StepDown: unsupported image URL scheme %@", scheme);
        [failures setObject:[NSDate date] forKey:key];
        return nil;
    }
    [pending addObject:key];
    operation = [[NSInvocationOperation alloc] initWithTarget:self
        selector:@selector(download:) object:url];
    [downloads addOperation:operation];
    RELEASE(operation);
    return nil;
}

+ (void)download:(NSURL *)url
{
    CREATE_AUTORELEASE_POOL(pool);
    NSMutableData *data = [NSMutableData data];
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    CURL *handle = curlReady ? curl_easy_init() : NULL;
    CURLcode code = CURLE_FAILED_INIT;
    long status = 0;

    [result setObject:url forKey:@"url"];
    if (handle != NULL) {
        curl_easy_setopt(handle, CURLOPT_URL,
            [[url absoluteString] UTF8String]);
        curl_easy_setopt(handle, CURLOPT_FOLLOWLOCATION, 1L);
        curl_easy_setopt(handle, CURLOPT_MAXREDIRS, 10L);
        curl_easy_setopt(handle, CURLOPT_CONNECTTIMEOUT, 10L);
        curl_easy_setopt(handle, CURLOPT_TIMEOUT, 30L);
        curl_easy_setopt(handle, CURLOPT_NOSIGNAL, 1L);
        curl_easy_setopt(handle, CURLOPT_FAILONERROR, 1L);
        curl_easy_setopt(handle, CURLOPT_USERAGENT, "StepDown/1.0");
#if LIBCURL_VERSION_NUM >= 0x075500
        curl_easy_setopt(handle, CURLOPT_PROTOCOLS_STR, "http,https");
        curl_easy_setopt(handle, CURLOPT_REDIR_PROTOCOLS_STR, "http,https");
#else
        curl_easy_setopt(handle, CURLOPT_PROTOCOLS,
            (long)(CURLPROTO_HTTP | CURLPROTO_HTTPS));
        curl_easy_setopt(handle, CURLOPT_REDIR_PROTOCOLS,
            (long)(CURLPROTO_HTTP | CURLPROTO_HTTPS));
#endif
        curl_easy_setopt(handle, CURLOPT_WRITEFUNCTION, StepDownReceiveImage);
        curl_easy_setopt(handle, CURLOPT_WRITEDATA, data);
        code = curl_easy_perform(handle);
        curl_easy_getinfo(handle, CURLINFO_RESPONSE_CODE, &status);
        curl_easy_cleanup(handle);
    }
    if (code == CURLE_OK && status >= 200 && status < 300) {
        [result setObject:data forKey:@"data"];
    } else {
        [result setObject:[NSString stringWithFormat:@"%s (HTTP %ld)",
            curl_easy_strerror(code), status] forKey:@"error"];
    }
    [self performSelectorOnMainThread:@selector(finish:)
        withObject:result waitUntilDone:NO];
    RELEASE(pool);
}

+ (void)finish:(NSDictionary *)result
{
    NSURL *url = [result objectForKey:@"url"];
    NSString *key = [url absoluteString];
    NSData *data = [result objectForKey:@"data"];
    NSImage *image = nil;

    [pending removeObject:key];
    if (data != nil) {
        image = AUTORELEASE([[NSImage alloc] initWithData:data]);
    }
    if (image != nil && [image isValid]) {
        [images setObject:image forKey:key];
        [failures removeObjectForKey:key];
    } else {
        /* Avoid logging query strings: signed image URLs may contain tokens. */
        NSLog(@"StepDown: image from %@ failed: %@", [url host],
            [result objectForKey:@"error"] != nil ?
            [result objectForKey:@"error"] : @"unsupported or invalid image");
        [failures setObject:[NSDate date] forKey:key];
    }
    [[NSNotificationCenter defaultCenter]
        postNotificationName:StepDownImageDidLoadNotification object:url];
}

@end
