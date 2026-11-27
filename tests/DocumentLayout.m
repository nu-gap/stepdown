#import "StepDownDocument.h"
#import "MarkdownRenderer.h"
#import "StepDownLinkOpener.h"
#import "AppDelegate.h"
#import <math.h>

@interface StepDownDocument (LayoutTests)

- (void)updatePreview;

@end

static NSURL *openedURL;

@interface LinkTestDocument : StepDownDocument

@end

@implementation LinkTestDocument

- (void)openPreviewURL:(NSURL *)url
{
    ASSIGN(openedURL, url);
}

@end

static void Check(BOOL condition, NSString *message)
{
    if (!condition) {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

#ifdef __linux__
@interface AppDelegate (PreferenceTests)

- (void)buildMenu;
- (void)toggleLinuxBrowser:(id)sender;
- (BOOL)validateMenuItem:(NSMenuItem *)item;

@end

static NSString *browserTool;
static NSUInteger workspaceOpens;

@interface TestLinkOpener : StepDownLinkOpener

@end

@implementation TestLinkOpener

- (NSString *)browserToolPath
{
    return browserTool;
}

- (void)openWithWorkspace:(NSURL *)url
{
    workspaceOpens++;
    ASSIGN(openedURL, url);
}

@end

static void DrainBrowserTasks(StepDownLinkOpener *opener)
{
    NSDate *deadline;

    deadline = [NSDate dateWithTimeIntervalSinceNow:3.0];
    while ([[opener valueForKey:@"browserTasks"] count] > 0 &&
           [deadline timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runUntilDate:
            [NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    Check([[opener valueForKey:@"browserTasks"] count] == 0,
        @"Browser tasks must be reaped asynchronously");
}

static id FindMenuItem(NSMenu *menu, NSString *title)
{
    NSUInteger i;
    id item;
    id found;

    for (i = 0; i < [menu numberOfItems]; i++) {
        item = [menu itemAtIndex:i];
        if ([[item title] isEqual:title]) {
            return item;
        }
        found = FindMenuItem([item submenu], title);
        if (found != nil) {
            return found;
        }
    }
    return nil;
}

static void CheckBrowserPreference(void)
{
    TestLinkOpener *opener;
    AppDelegate *app;
    NSMenuItem *item;
    NSURL *webURL;
    id previous;

    previous = RETAIN([[NSUserDefaults standardUserDefaults]
        objectForKey:@"PreferLinuxDefaultBrowser"]);
    Check([StepDownLinkOpener prefersLinuxBrowser],
        @"Linux browser preference must default to enabled");
    app = [[AppDelegate alloc] init];
    [app buildMenu];
    item = (NSMenuItem *)FindMenuItem([NSApp mainMenu],
        @"Use Linux Default Browser");
    Check(item != nil && [item state] == NSOnState,
        @"Preferences menu must expose the enabled browser setting");
    [app toggleLinuxBrowser:item];
    Check(![StepDownLinkOpener prefersLinuxBrowser] &&
        [item state] == NSOffState,
        @"Menu toggle must update the persistent preference and checkmark");

    opener = [[TestLinkOpener alloc] init];
    webURL = [NSURL URLWithString:@"https://example.com/?a=1&b=2"];
    browserTool = @"/bin/true";
    workspaceOpens = 0;
    [opener openURL:webURL];
    Check(workspaceOpens == 1,
        @"Disabled preference must use the GNUstep handler");
    [app toggleLinuxBrowser:item];
    [opener openURL:webURL];
    DrainBrowserTasks(opener);
    Check(workspaceOpens == 1,
        @"Successful Linux opening must take priority over GNUstep");
    browserTool = @"/bin/false";
    [opener openURL:webURL];
    DrainBrowserTasks(opener);
    Check(workspaceOpens == 2 && [openedURL isEqual:webURL],
        @"Failed Linux opening must fall back with the original URL");
    browserTool = nil;
    [opener openURL:webURL];
    Check(workspaceOpens == 3, @"Missing xdg-open must fall back");
    browserTool = @"/nonexistent/stepdown-test-xdg-open";
    [opener openURL:webURL];
    Check(workspaceOpens == 4, @"Launch exceptions must fall back");
    browserTool = @"/bin/true";
    [opener openURL:[NSURL URLWithString:@"mailto:test@example.com"]];
    [opener openURL:[NSURL fileURLWithPath:@"/tmp/guide.md"]];
    Check(workspaceOpens == 6,
        @"Mail and file links must keep using the workspace");
    [StepDownLinkOpener setPrefersLinuxBrowser:NO];
    [app validateMenuItem:item];
    Check([item state] == NSOffState,
        @"Menu validation must reflect preference changes");
    [[NSUserDefaults standardUserDefaults] setObject:previous
        forKey:@"PreferLinuxDefaultBrowser"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    RELEASE(previous);
    DESTROY(openedURL);
    RELEASE(opener);
    [NSApp setMainMenu:nil];
    RELEASE(app);
}

#endif

static void CheckLinks(void)
{
    NSAttributedString *rendered;
    NSURL *base;
    NSURL *link;
    NSRange range;
    NSArray *labels;
    NSArray *destinations;
    NSUInteger i;

    base = [NSURL URLWithString:@"file:///tmp/notes/"];
    rendered = [MarkdownRenderer attributedStringFromMarkdown:
        @"[Web](https://example.com/a_(b)) and **[Local](guide.md)** "
        @"[**Mail**](mailto:test@example.com)\n"
        @"`[Code](https://example.com)`\n"
        @"```\n[Block](https://example.com)\n```\n"
        @"[Broken](https://example.com\n" baseURL:base];
    labels = [NSArray arrayWithObjects:@"Web", @"Local", @"Mail", nil];
    destinations = [NSArray arrayWithObjects:@"https://example.com/a_(b)",
        @"file:///tmp/notes/guide.md", @"mailto:test@example.com", nil];
    for (i = 0; i < [labels count]; i++) {
        range = [[rendered string] rangeOfString:[labels objectAtIndex:i]];
        Check(range.location != NSNotFound, @"Link labels must remain visible");
        link = [rendered attribute:NSLinkAttributeName atIndex:range.location
            effectiveRange:NULL];
        Check([[link absoluteString] isEqual:[destinations objectAtIndex:i]],
            @"Links must preserve and resolve their destinations");
    }
    labels = [NSArray arrayWithObjects:@"[Code](https://example.com)",
        @"[Block](https://example.com)", @"[Broken](https://example.com", nil];
    for (i = 0; i < [labels count]; i++) {
        range = [[rendered string] rangeOfString:[labels objectAtIndex:i]];
        Check(range.location != NSNotFound,
            @"Code and incomplete links must remain literal");
        Check([rendered attribute:NSLinkAttributeName atIndex:range.location
            effectiveRange:NULL] == nil, @"Literal text must not be clickable");
    }
}

static void ClickPreviewLink(NSTextView *view, NSUInteger index)
{
    NSLayoutManager *layout;
    NSRange glyphs;
    NSRect rect;
    NSPoint point;
    NSEvent *event;

    layout = [view layoutManager];
    [layout ensureLayoutForTextContainer:[view textContainer]];
    glyphs = [layout glyphRangeForCharacterRange:NSMakeRange(index, 1)
        actualCharacterRange:NULL];
    rect = [layout boundingRectForGlyphRange:glyphs
        inTextContainer:[view textContainer]];
    point = NSMakePoint(NSMinX(rect) + 1, NSMidY(rect));
    point.x += [view textContainerOrigin].x;
    point.y += [view textContainerOrigin].y;
    point = [view convertPoint:point toView:nil];
    event = [NSEvent mouseEventWithType:NSLeftMouseUp location:point
        modifierFlags:0 timestamp:0 windowNumber:[[view window] windowNumber]
        context:nil eventNumber:1 clickCount:1 pressure:0];
    [NSApp postEvent:event atStart:YES];
    event = [NSEvent mouseEventWithType:NSLeftMouseDown location:point
        modifierFlags:0 timestamp:0 windowNumber:[[view window] windowNumber]
        context:nil eventNumber:0 clickCount:1 pressure:1];
    [view mouseDown:event];
}

static void CheckReferenceLinks(StepDownDocument *document, NSString *path)
{
    NSString *markdown;
    NSTextView *editor;
    NSTextView *preview;
    NSArray *labels;
    NSArray *destinations;
    NSString *destination;
    NSRange range;
    NSUInteger i;
    NSAttributedString *rendered;

    markdown = path != nil ? [NSString stringWithContentsOfFile:path
        encoding:NSUTF8StringEncoding error:NULL] :
        @"See [historical API reference][sun-manual].\n"
        @"See [pages C-8–C-9][palette-reference].\n"
        @"The [OPENSTEP 4.1 release notes][next-release-notes].\n\n"
        @"[sun-manual]: https://docs.oracle.com/cd/E19957-01/802-2110/802-2110.pdf\n"
        @"[palette-reference]: https://docs.oracle.com/cd/E19957-01/802-2110/802-2110.pdf#page=462\n"
        @"[next-release-notes]: https://www.nextop.de/NeXTAnswers/2473.html\n";
    Check(markdown != nil, @"Reference-link test document must load");
    editor = [document valueForKey:@"editorView"];
    preview = [document valueForKey:@"previewView"];
    [editor setString:markdown];
    [document updatePreview];
    labels = [NSArray arrayWithObjects:@"historical API reference",
        @"pages C-8–C-9", @"OPENSTEP 4.1 release notes", nil];
    destinations = [NSArray arrayWithObjects:
        @"https://docs.oracle.com/cd/E19957-01/802-2110/802-2110.pdf",
        @"https://docs.oracle.com/cd/E19957-01/802-2110/802-2110.pdf#page=462",
        @"https://www.nextop.de/NeXTAnswers/2473.html", nil];
    for (i = 0; i < [labels count]; i++) {
        range = [[preview string] rangeOfString:[labels objectAtIndex:i]
            options:NSBackwardsSearch];
        Check(range.location != NSNotFound, @"Reference label must be visible");
        Check([[[preview textStorage] attribute:NSUnderlineStyleAttributeName
            atIndex:range.location effectiveRange:NULL] intValue] != 0,
            @"Reference links must have visible link styling");
        [preview scrollRangeToVisible:range];
        DESTROY(openedURL);
        ClickPreviewLink(preview, range.location);
        destination = [destinations objectAtIndex:i];
        Check([[openedURL absoluteString] isEqual:destination],
            @"Mouse clicks must open resolved reference URLs and fragments");
    }
    Check([[preview string] rangeOfString:@"[sun-manual]"].location == NSNotFound,
        @"Reference markup and definition lines must not appear in preview");
    rendered = [MarkdownRenderer attributedStringFromMarkdown:
        @"[Guide][] [GUIDE] [label][ Mixed   CASE ] [missing]\n"
        @"`[GUIDE]`\n```\n[hidden]: https://wrong.example\n```\n"
        @"[hidden]\n[guide]: <https://example.com/first> \"Title\"\n"
        @"[GUIDE]: https://example.com/second\n"
        @"[mixed case]: https://example.com/mixed\n"];
    Check([[rendered string] hasPrefix:@"Guide GUIDE label [missing]"],
        @"Collapsed, shortcut and normalized references must resolve");
    Check([[[rendered attribute:NSLinkAttributeName atIndex:0
        effectiveRange:NULL] absoluteString]
        isEqual:@"https://example.com/first"],
        @"First reference definition must win");
    range = [[rendered string] rangeOfString:@"[hidden]" options:NSBackwardsSearch];
    Check([rendered attribute:NSLinkAttributeName atIndex:range.location
        effectiveRange:NULL] == nil, @"Code must not define references");
    DESTROY(openedURL);
}

static CGFloat ScrollProgress(NSTextView *view)
{
    NSClipView *clip = [[view enclosingScrollView] contentView];
    CGFloat range = NSHeight([view frame]) - NSHeight([clip bounds]);
    return range > 0 ? NSMinY([clip bounds]) / range : 0;
}

static void CheckScroll(NSTextView *source, NSTextView *target, CGFloat progress)
{
    NSClipView *clip = [[source enclosingScrollView] contentView];
    CGFloat range = NSHeight([source frame]) - NSHeight([clip bounds]);
    [clip scrollToPoint:NSMakePoint(0, range * progress)];
    [[source enclosingScrollView] reflectScrolledClipView:clip];
    Check(fabs(ScrollProgress(source) - ScrollProgress(target)) < 0.005,
        @"Both panes must track the same scroll progress");
}

static void CheckWrapping(NSTextView *view)
{
    NSClipView *clip = [[view enclosingScrollView] contentView];
    NSLayoutManager *layout = [view layoutManager];
    NSTextContainer *container = [view textContainer];
    NSRect used;
    [layout ensureLayoutForTextContainer:container];
    used = [layout usedRectForTextContainer:container];
    Check(fabs(NSWidth([view frame]) - NSWidth([clip bounds])) < 1,
        @"Text view must fit its viewport");
    Check(NSMaxX(used) <= [container containerSize].width + 1,
        @"Text must wrap within the text container");
    Check(NSHeight(used) > NSHeight([clip bounds]), @"Long document must scroll vertically");
}

int main(int argc, const char **argv)
{
    CREATE_AUTORELEASE_POOL(pool);
    StepDownDocument *document;
    NSTextView *editor;
    NSTextView *preview;
    NSWindow *window;
    NSSplitView *split;
    NSMutableString *text;
    NSUInteger i;

    [NSApplication sharedApplication];
    CheckLinks();
#ifdef __linux__
    CheckBrowserPreference();
#endif
    document = [[LinkTestDocument alloc] initWithDelegate:nil];
    editor = [document valueForKey:@"editorView"];
    preview = [document valueForKey:@"previewView"];
    [editor setString:@"[Open](https://example.com)"];
    [document updatePreview];
    [document showWindow];
    ClickPreviewLink(preview, 0);
    Check([[openedURL absoluteString] isEqual:@"https://example.com"],
        @"Clicking a preview link must request opening its destination");
    DESTROY(openedURL);
    CheckReferenceLinks(document, argc > 1 ?
        [NSString stringWithUTF8String:argv[1]] : nil);
    window = [document valueForKey:@"window"];
    split = (NSSplitView *)[[editor enclosingScrollView] superview];
    text = [NSMutableString string];
    for (i = 0; i < 100; i++) {
        [text appendString:@"# Heading\nA long paragraph with **bold text** and words that should wrap across several lines in either pane when the window is narrow. More words to ensure that there is plenty of text to wrap.\n\n"];
    }
    [editor setString:text];
    [document updatePreview];
    CheckWrapping(editor);
    CheckWrapping(preview);
    CheckScroll(editor, preview, 0.5);
    CheckScroll(preview, editor, 0.25);
    CheckScroll(editor, preview, 1.0);
    CheckScroll(preview, editor, 0.0);
    [window setContentSize:NSMakeSize(600, 400)];
    [split adjustSubviews];
    CheckWrapping(editor);
    CheckWrapping(preview);
    CheckScroll(preview, editor, 0.6);
    [document updatePreview];
    Check(fabs(ScrollProgress(editor) - ScrollProgress(preview)) < 0.005,
        @"Preview updates must preserve synchronization");
    [split setPosition:180 ofDividerAtIndex:0];
    CheckWrapping(editor);
    CheckWrapping(preview);
    CheckScroll(editor, preview, 0.8);
    [editor setString:@"Short document"];
    [document updatePreview];
    Check(ScrollProgress(editor) == 0 && ScrollProgress(preview) == 0,
        @"Short documents must return both panes to the top");
    RELEASE(document);
    NSLog(@"PASS: links, browser preferences, fallback, layout and scrolling");
    RELEASE(pool);
    return 0;
}
