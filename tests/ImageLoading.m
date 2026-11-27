#import "MarkdownRenderer.h"
#import "StepDownDocument.h"
#import "StepDownImageLoader.h"

@interface StepDownDocument (ImageTests)

- (void)updatePreview;

@end

static NSUInteger completions;

@interface ImageObserver : NSObject

- (void)completed:(NSNotification *)notification;

@end

@implementation ImageObserver

- (void)completed:(NSNotification *)notification
{
    completions++;
}

@end

static void Check(BOOL condition, NSString *message)
{
    if (!condition) {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

static NSTextAttachment *Attachment(NSAttributedString *text)
{
    NSUInteger i;

    for (i = 0; i < [text length]; i++) {
        id value = [text attribute:NSAttachmentAttributeName atIndex:i
            effectiveRange:NULL];
        if (value != nil) return value;
    }
    return nil;
}

static void WaitForCompletions(NSUInteger count)
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:8.0];

    while (completions < count && [deadline timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runUntilDate:
            [NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    Check(completions == count, @"Downloads must complete exactly once");
}

int main(int argc, const char **argv)
{
    CREATE_AUTORELEASE_POOL(pool);
    NSURL *base;
    NSString *host;
    NSAttributedString *text;
    NSTextAttachment *attachment;
    NSSize size;
    ImageObserver *observer;
    StepDownDocument *document;
    NSTextView *editor;
    NSTextView *preview;
    NSDate *started;
    NSArray *examples;
    NSUInteger i;

    [NSApplication sharedApplication];
    Check(argc == 2, @"Expected fixture server URL");
    host = [NSString stringWithUTF8String:argv[1]];
    base = [NSURL fileURLWithPath:
        [[[NSFileManager defaultManager] currentDirectoryPath]
            stringByAppendingString:@"/"]];
    examples = [NSArray arrayWithObjects:
        @"![icon](resources/StepDown.png)",
        @"![icon](<resources/StepDown.png> \"title\")",
        @"![icon][pic]\n\n[pic]: resources/StepDown.png",
        @"![icon][]\n\n[icon]: resources/StepDown.png",
        @"![icon]\n\n[icon]: resources/StepDown.png",
        @"<img src=\"resources/StepDown.png\" alt=\"icon\">", nil];
    for (i = 0; i < [examples count]; i++) {
        text = [MarkdownRenderer attributedStringFromMarkdown:
            [examples objectAtIndex:i] baseURL:base maxImageWidth:40.0];
        attachment = Attachment(text);
        Check(attachment != nil, @"Local image markup must produce attachment");
        size = [[attachment attachmentCell] cellSize];
        Check(size.width > 0 && size.width <= 40.0 && size.height > 0,
            @"Image attachment must have scaled, nonzero dimensions");
    }
    text = [MarkdownRenderer attributedStringFromMarkdown:
        @"`![icon](resources/StepDown.png)`" baseURL:base];
    Check(Attachment(text) == nil, @"Code spans must not load images");
    text = [MarkdownRenderer attributedStringFromMarkdown:
        @"![missing](resources/nonexistent.png)" baseURL:base];
    Check([[text string] isEqual:@"missing\n"],
        @"Missing local image must retain alt text");

    observer = [[ImageObserver alloc] init];
    [[NSNotificationCenter defaultCenter] addObserver:observer
        selector:@selector(completed:)
        name:StepDownImageDidLoadNotification object:nil];
    document = [[StepDownDocument alloc] initWithDelegate:nil];
    editor = [document valueForKey:@"editorView"];
    preview = [document valueForKey:@"previewView"];
    [editor setString:[NSString stringWithFormat:@"![remote](%@/redirect)",
        host]];
    started = [NSDate date];
    [document updatePreview];
    [document updatePreview];
    Check(-[started timeIntervalSinceNow] < 0.5,
        @"A delayed download must not block rendering");
    Check(Attachment([preview textStorage]) == nil,
        @"Pending image must initially display alt text");
    WaitForCompletions(1);
    Check(Attachment([preview textStorage]) != nil,
        @"Redirected image must refresh the document automatically");
    Check([[preview layoutManager] usedRectForTextContainer:
        [preview textContainer]].size.height > 0,
        @"Downloaded image must participate in text layout");
    [document updatePreview];
    Check(completions == 1, @"Cached image must not download again");

    [editor setString:[NSString stringWithFormat:
        @"![bad](%@/invalid) ![missing](%@/missing)", host, host]];
    [document updatePreview];
    WaitForCompletions(3);
    Check(Attachment([preview textStorage]) == nil,
        @"Invalid data and HTTP failures must not create attachments");
    Check([[[preview textStorage] string] isEqual:@"bad missing\n"],
        @"Failed remote images must preserve alt text");
    [document updatePreview];
    [[NSRunLoop currentRunLoop] runUntilDate:
        [NSDate dateWithTimeIntervalSinceNow:0.2]];
    Check(completions == 3, @"Failures must not cause a retry loop");
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    RELEASE(observer);
    RELEASE(document);
    NSLog(@"PASS: image parsing, loading, redirects, cache and layout");
    RELEASE(pool);
    return 0;
}
