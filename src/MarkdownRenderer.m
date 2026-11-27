#import "MarkdownRenderer.h"
#import "StepDownImageLoader.h"

#ifndef AUTORELEASE
#define AUTORELEASE(object) [(object) autorelease]
#endif

static NSFont *StepDownFont(NSString *family, CGFloat size, BOOL bold, BOOL italic)
{
    NSFontManager *manager;
    NSFont *base;
    NSFont *font;
    unsigned int traits;

    base = [NSFont fontWithName:family size:size];
    if (base == nil) {
        base = [NSFont systemFontOfSize:size];
    }

    traits = 0;
    if (bold) {
        traits |= NSBoldFontMask;
    }
    if (italic) {
        traits |= NSItalicFontMask;
    }

    manager = [NSFontManager sharedFontManager];
    font = [manager convertFont:base toHaveTrait:traits];
    if (font == nil) {
        font = base;
    }
    return font;
}

static NSColor *StepDownPreviewTextColor(void)
{
    return [NSColor blackColor];
}

static NSColor *StepDownPreviewMutedTextColor(void)
{
    return [NSColor colorWithCalibratedWhite:0.35 alpha:1.0];
}

static NSDictionary *StepDownAttrs(NSFont *font, NSColor *color)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
        font, NSFontAttributeName,
        color, NSForegroundColorAttributeName,
        nil];
}

static NSString *StepDownTrimLeft(NSString *string)
{
    NSUInteger i;
    NSUInteger length;
    unichar ch;

    length = [string length];
    i = 0;
    while (i < length) {
        ch = [string characterAtIndex:i];
        if (ch != ' ' && ch != '\t') {
            break;
        }
        i++;
    }
    return [string substringFromIndex:i];
}

static BOOL StepDownHasPrefix(NSString *string, NSString *prefix)
{
    if ([string length] < [prefix length]) {
        return NO;
    }
    return [string hasPrefix:prefix];
}

static BOOL StepDownIsRule(NSString *line)
{
    NSString *trimmed;
    NSUInteger i;
    NSUInteger count;
    NSUInteger length;
    unichar first;
    unichar ch;

    trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    length = [trimmed length];
    if (length < 3) {
        return NO;
    }

    first = [trimmed characterAtIndex:0];
    if (first != '-' && first != '*' && first != '_') {
        return NO;
    }

    count = 0;
    for (i = 0; i < length; i++) {
        ch = [trimmed characterAtIndex:i];
        if (ch == first) {
            count++;
        } else if (ch != ' ' && ch != '\t') {
            return NO;
        }
    }
    return count >= 3;
}

static BOOL StepDownOrderedMarkerLength(NSString *line, NSUInteger *markerLength)
{
    NSUInteger i;
    NSUInteger length;
    unichar ch;

    length = [line length];
    i = 0;
    while (i < length) {
        ch = [line characterAtIndex:i];
        if (ch < '0' || ch > '9') {
            break;
        }
        i++;
    }

    if (i == 0 || i + 1 >= length) {
        return NO;
    }
    if ([line characterAtIndex:i] != '.') {
        return NO;
    }
    ch = [line characterAtIndex:i + 1];
    if (ch != ' ' && ch != '\t') {
        return NO;
    }

    *markerLength = i + 2;
    return YES;
}

static NSString *StepDownStripLinkMarkup(NSString *text)
{
    NSMutableString *out;
    NSUInteger i;
    NSUInteger length;
    NSRange closeText;
    NSRange openURL;
    NSRange closeURL;
    NSString *label;

    out = [NSMutableString string];
    length = [text length];
    i = 0;

    while (i < length) {
        if ([text characterAtIndex:i] == '[') {
            closeText = [text rangeOfString:@"](" options:0 range:NSMakeRange(i, length - i)];
            if (closeText.location != NSNotFound) {
                openURL.location = closeText.location + 2;
                openURL.length = length - openURL.location;
                closeURL = [text rangeOfString:@")" options:0 range:openURL];
                if (closeURL.location != NSNotFound) {
                    label = [text substringWithRange:NSMakeRange(i + 1, closeText.location - i - 1)];
                    [out appendString:label];
                    i = closeURL.location + 1;
                    continue;
                }
            }
        }
        [out appendFormat:@"%C", [text characterAtIndex:i]];
        i++;
    }

    return out;
}

static BOOL StepDownLineHasPipe(NSString *line)
{
    return [line rangeOfString:@"|"].location != NSNotFound;
}

static NSArray *StepDownTableCellsFromLine(NSString *line)
{
    NSString *trimmed;
    NSArray *parts;
    NSMutableArray *cells;
    NSUInteger i;
    NSUInteger count;
    NSString *part;

    trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([trimmed hasPrefix:@"|"]) {
        trimmed = [trimmed substringFromIndex:1];
    }
    if ([trimmed hasSuffix:@"|"] && [trimmed length] > 0) {
        trimmed = [trimmed substringToIndex:[trimmed length] - 1];
    }

    parts = [trimmed componentsSeparatedByString:@"|"];
    cells = [NSMutableArray arrayWithCapacity:[parts count]];
    count = [parts count];
    for (i = 0; i < count; i++) {
        part = [[parts objectAtIndex:i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        [cells addObject:part];
    }
    return cells;
}

static BOOL StepDownIsTableSeparatorLine(NSString *line)
{
    NSArray *cells;
    NSUInteger i;
    NSUInteger count;
    NSString *cell;
    NSUInteger j;
    NSUInteger length;
    unichar ch;
    BOOL hasDash;

    cells = StepDownTableCellsFromLine(line);
    count = [cells count];
    if (count == 0) {
        return NO;
    }

    hasDash = NO;
    for (i = 0; i < count; i++) {
        cell = [cells objectAtIndex:i];
        length = [cell length];
        if (length == 0) {
            return NO;
        }
        for (j = 0; j < length; j++) {
            ch = [cell characterAtIndex:j];
            if (ch == '-') {
                hasDash = YES;
                continue;
            }
            if (ch != ':') {
                return NO;
            }
        }
    }

    return hasDash;
}

static NSArray *StepDownNormalizeTableRow(NSArray *row, NSUInteger columnCount)
{
    NSMutableArray *normalized;
    NSUInteger i;

    normalized = [NSMutableArray arrayWithCapacity:columnCount];
    for (i = 0; i < columnCount; i++) {
        if (i < [row count]) {
            [normalized addObject:[row objectAtIndex:i]];
        } else {
            [normalized addObject:@""];
        }
    }
    return normalized;
}

static NSImage *StepDownTableImageFromRows(NSArray *rows, NSFont *font, NSColor *textColor)
{
    NSUInteger rowCount;
    NSUInteger columnCount;
    NSMutableArray *widths;
    NSUInteger i;
    NSUInteger j;
    NSArray *row;
    NSString *cell;
    NSUInteger cellLength;
    NSUInteger width;
    NSDictionary *textAttrs;
    NSDictionary *headerTextAttrs;
    CGFloat hPadding;
    CGFloat vPadding;
    CGFloat rowHeight;
    CGFloat tableWidth;
    CGFloat tableHeight;
    NSImage *image;
    NSColor *borderColor;
    NSColor *headerBackgroundColor;
    NSColor *bodyBackgroundColor;
    NSColor *headerTextColor;
    CGFloat x;
    CGFloat y;
    CGFloat cellWidth;
    NSRect cellRect;
    NSSize textSize;
    NSString *displayText;
    NSPoint textPoint;

    rowCount = [rows count];
    if (rowCount == 0) {
        return nil;
    }

    columnCount = [[rows objectAtIndex:0] count];
    if (columnCount == 0) {
        return nil;
    }

    textAttrs = StepDownAttrs(font, textColor);
    hPadding = 8.0;
    vPadding = 5.0;
    rowHeight = ceil([font ascender] - [font descender] + [font leading] + (vPadding * 2.0));
    if (rowHeight < 20.0) {
        rowHeight = 20.0;
    }

    widths = [NSMutableArray arrayWithCapacity:columnCount];
    for (i = 0; i < columnCount; i++) {
        [widths addObject:[NSNumber numberWithFloat:56.0]];
    }

    for (i = 0; i < rowCount; i++) {
        row = [rows objectAtIndex:i];
        for (j = 0; j < columnCount; j++) {
            cell = StepDownStripLinkMarkup([row objectAtIndex:j]);
            textSize = [cell sizeWithAttributes:textAttrs];
            cellLength = (NSUInteger)ceil(textSize.width + (hPadding * 2.0));
            width = (NSUInteger)ceil([[widths objectAtIndex:j] floatValue]);
            if (cellLength > width) {
                [widths replaceObjectAtIndex:j withObject:[NSNumber numberWithUnsignedInteger:cellLength]];
            }
        }
    }

    tableWidth = 1.0;
    for (j = 0; j < columnCount; j++) {
        tableWidth += [[widths objectAtIndex:j] floatValue] + 1.0;
    }
    tableHeight = 1.0 + ((CGFloat)rowCount * (rowHeight + 1.0));

    image = [[[NSImage alloc] initWithSize:NSMakeSize(tableWidth, tableHeight)] autorelease];
    if (image == nil) {
        return nil;
    }

    borderColor = [NSColor colorWithCalibratedWhite:0.76 alpha:1.0];
    headerBackgroundColor = [NSColor colorWithCalibratedWhite:0.93 alpha:1.0];
    bodyBackgroundColor = [NSColor whiteColor];
    headerTextColor = [NSColor colorWithCalibratedWhite:0.08 alpha:1.0];
    headerTextAttrs = StepDownAttrs(font, headerTextColor);

    [image lockFocus];
    [[NSColor clearColor] setFill];
    NSRectFill(NSMakeRect(0, 0, tableWidth, tableHeight));

    y = tableHeight - 1.0;
    for (i = 0; i < rowCount; i++) {
        row = [rows objectAtIndex:i];

        y -= rowHeight;
        x = 1.0;
        for (j = 0; j < columnCount; j++) {
            cellWidth = [[widths objectAtIndex:j] floatValue];
            cellRect = NSMakeRect(x, y, cellWidth, rowHeight);

            if (i == 0) {
                [headerBackgroundColor setFill];
            } else {
                [bodyBackgroundColor setFill];
            }
            NSRectFill(cellRect);

            displayText = StepDownStripLinkMarkup([row objectAtIndex:j]);
            if (i == 0) {
                textSize = [displayText sizeWithAttributes:headerTextAttrs];
            } else {
                textSize = [displayText sizeWithAttributes:textAttrs];
            }
            textPoint = NSMakePoint(x + hPadding,
                                    y + floor((rowHeight - textSize.height) / 2.0));
            if (i == 0) {
                [displayText drawAtPoint:textPoint withAttributes:headerTextAttrs];
            } else {
                [displayText drawAtPoint:textPoint withAttributes:textAttrs];
            }

            [borderColor setStroke];
            [NSBezierPath strokeRect:cellRect];

            x += cellWidth + 1.0;
        }

        y -= 1.0;
    }

    [image unlockFocus];
    return image;
}

static void StepDownAppendTable(NSMutableAttributedString *target, NSArray *rows, NSFont *font, NSColor *color)
{
    NSImage *image;
    NSTextAttachment *attachment;
    NSTextAttachmentCell *cell;
    NSMutableAttributedString *piece;

    image = StepDownTableImageFromRows(rows, font, color);
    if (image == nil) {
        return;
    }

    attachment = [[[NSTextAttachment alloc] init] autorelease];
    cell = [[[NSTextAttachmentCell alloc] initImageCell:image] autorelease];
    [attachment setAttachmentCell:cell];

    piece = [[[NSMutableAttributedString alloc] initWithAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]] autorelease];
    [target appendAttributedString:piece];

    piece = [[[NSMutableAttributedString alloc] initWithString:@"\n" attributes:StepDownAttrs(font, color)] autorelease];
    [target appendAttributedString:piece];
}

static NSImage *StepDownImageFromSource(NSString *source, NSURL *baseURL)
{
    NSURL *url;
    NSString *trimmed;

    trimmed = [source stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([trimmed length] == 0) {
        return nil;
    }
    if ([trimmed isAbsolutePath]) {
        url = [NSURL fileURLWithPath:trimmed];
    } else {
        url = [NSURL URLWithString:trimmed relativeToURL:baseURL];
        if ([url scheme] == nil && baseURL == nil) {
            url = [NSURL fileURLWithPath:trimmed];
        }
    }
    return [StepDownImageLoader imageForURL:url];
}

static BOOL StepDownExtractHTMLImageTag(NSString *text, NSUInteger startIndex, NSUInteger *endIndex, NSString **sourceOut, NSString **altOut)
{
    NSRange closeRange;
    NSRange tagRange;
    NSString *tag;
    NSString *lowerTag;
    NSUInteger srcLocation;
    NSUInteger altLocation;
    NSUInteger valueStart;
    NSUInteger valueEnd;
    NSString *source;
    NSString *altText;
    unichar ch;

    if (startIndex + 4 > [text length]) {
        return NO;
    }

    tagRange = NSMakeRange(startIndex, 4);
    if ([[[text substringWithRange:tagRange] lowercaseString] caseInsensitiveCompare:@"<img"] != NSOrderedSame) {
        return NO;
    }

    closeRange = [text rangeOfString:@">" options:0 range:NSMakeRange(startIndex, [text length] - startIndex)];
    if (closeRange.location == NSNotFound) {
        return NO;
    }

    tagRange = NSMakeRange(startIndex, closeRange.location - startIndex + 1);
    tag = [text substringWithRange:tagRange];
    lowerTag = [tag lowercaseString];

    srcLocation = [lowerTag rangeOfString:@"src"].location;
    if (srcLocation == NSNotFound) {
        return NO;
    }

    valueStart = srcLocation + 3;
    while (valueStart < [tag length]) {
        ch = [tag characterAtIndex:valueStart];
        if (ch != ' ' && ch != '\t') {
            break;
        }
        valueStart++;
    }
    if (valueStart >= [tag length] || [tag characterAtIndex:valueStart] != '=') {
        return NO;
    }
    valueStart++;
    while (valueStart < [tag length]) {
        ch = [tag characterAtIndex:valueStart];
        if (ch != ' ' && ch != '\t') {
            break;
        }
        valueStart++;
    }
    if (valueStart >= [tag length]) {
        return NO;
    }

    ch = [tag characterAtIndex:valueStart];
    if (ch == '"' || ch == '\'') {
        valueStart++;
        valueEnd = valueStart;
        while (valueEnd < [tag length] && [tag characterAtIndex:valueEnd] != ch) {
            valueEnd++;
        }
    } else {
        valueEnd = valueStart;
        while (valueEnd < [tag length]) {
            ch = [tag characterAtIndex:valueEnd];
            if (ch == ' ' || ch == '\t' || ch == '>') {
                break;
            }
            valueEnd++;
        }
    }

    if (valueEnd <= valueStart) {
        return NO;
    }

    source = [tag substringWithRange:NSMakeRange(valueStart, valueEnd - valueStart)];
    altText = @"";

    altLocation = [lowerTag rangeOfString:@"alt"].location;
    if (altLocation != NSNotFound) {
        valueStart = altLocation + 3;
        while (valueStart < [tag length]) {
            ch = [tag characterAtIndex:valueStart];
            if (ch != ' ' && ch != '\t') {
                break;
            }
            valueStart++;
        }
        if (valueStart < [tag length] && [tag characterAtIndex:valueStart] == '=') {
            valueStart++;
            while (valueStart < [tag length]) {
                ch = [tag characterAtIndex:valueStart];
                if (ch != ' ' && ch != '\t') {
                    break;
                }
                valueStart++;
            }
            if (valueStart < [tag length]) {
                ch = [tag characterAtIndex:valueStart];
                if (ch == '"' || ch == '\'') {
                    valueStart++;
                    valueEnd = valueStart;
                    while (valueEnd < [tag length] && [tag characterAtIndex:valueEnd] != ch) {
                        valueEnd++;
                    }
                } else {
                    valueEnd = valueStart;
                    while (valueEnd < [tag length]) {
                        ch = [tag characterAtIndex:valueEnd];
                        if (ch == ' ' || ch == '\t' || ch == '>') {
                            break;
                        }
                        valueEnd++;
                    }
                }
                if (valueEnd > valueStart) {
                    altText = [tag substringWithRange:NSMakeRange(valueStart, valueEnd - valueStart)];
                }
            }
        }
    }

    *endIndex = closeRange.location + 1;
    if (sourceOut != NULL) {
        *sourceOut = source;
    }
    if (altOut != NULL) {
        *altOut = altText;
    }
    return YES;
}

static void StepDownAppendImage(NSMutableAttributedString *target, NSString *source, NSString *altText, NSURL *baseURL, NSFont *baseFont, CGFloat maxImageWidth)
{
    NSImage *image;
    NSTextAttachment *attachment;
    NSTextAttachmentCell *cell;
    NSMutableAttributedString *piece;
    NSSize size;

    image = StepDownImageFromSource(source, baseURL);
    if (image == nil) {
        if ([altText length] > 0) {
            piece = [[[NSMutableAttributedString alloc] initWithString:altText attributes:StepDownAttrs(baseFont, StepDownPreviewTextColor())] autorelease];
            [target appendAttributedString:piece];
        }
        return;
    }

    /* Each layout needs its own size; keep the cached original unchanged. */
    image = [[image copy] autorelease];
    size = [image size];
    if (maxImageWidth > 0.0 && size.width > maxImageWidth && size.width > 0.0) {
        size.height = size.height * (maxImageWidth / size.width);
        size.width = maxImageWidth;
        [image setSize:size];
    }

    attachment = [[[NSTextAttachment alloc] init] autorelease];
    cell = [[[NSTextAttachmentCell alloc] initImageCell:image] autorelease];
    [attachment setAttachmentCell:cell];
    piece = [[[NSMutableAttributedString alloc] initWithAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]] autorelease];
    [target appendAttributedString:piece];
}

static NSString *StepDownReferenceKey(NSString *label)
{
    NSArray *parts;
    NSMutableArray *words;
    NSString *part;
    NSUInteger i;

    parts = [label componentsSeparatedByCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    words = [NSMutableArray array];
    for (i = 0; i < [parts count]; i++) {
        part = [parts objectAtIndex:i];
        if ([part length] > 0) {
            [words addObject:part];
        }
    }
    return [[words componentsJoinedByString:@" "] lowercaseString];
}

static BOOL StepDownReadReference(NSString *line, NSMutableDictionary *references)
{
    NSRange close;
    NSString *key;
    NSString *destination;
    NSRange end;

    if (![line hasPrefix:@"["]) {
        return NO;
    }
    close = [line rangeOfString:@"]:"];
    if (close.location == NSNotFound) {
        return NO;
    }
    key = StepDownReferenceKey([line substringWithRange:
        NSMakeRange(1, close.location - 1)]);
    destination = [[line substringFromIndex:NSMaxRange(close)]
        stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([destination hasPrefix:@"<"]) {
        end = [destination rangeOfString:@">"];
        if (end.location == NSNotFound) {
            return NO;
        }
        destination = [destination substringWithRange:
            NSMakeRange(1, end.location - 1)];
    } else {
        end = [destination rangeOfCharacterFromSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (end.location != NSNotFound) {
            destination = [destination substringToIndex:end.location];
        }
    }
    if ([key length] == 0 || [destination length] == 0 ||
        [NSURL URLWithString:destination] == nil) {
        return NO;
    }
    /* Markdown uses the first definition when an identifier is repeated. */
    if ([references objectForKey:key] == nil) {
        [references setObject:destination forKey:key];
    }
    return YES;
}

static void StepDownStyleLink(NSMutableAttributedString *text, NSURL *url)
{
    NSRange range;

    range = NSMakeRange(0, [text length]);
    [text addAttribute:NSLinkAttributeName value:[url absoluteURL] range:range];
    [text addAttribute:NSForegroundColorAttributeName
        value:[NSColor blueColor] range:range];
    [text addAttribute:NSUnderlineStyleAttributeName
        value:[NSNumber numberWithInt:NSUnderlineStyleSingle] range:range];
}

static BOOL StepDownExtractMarkdownImage(NSString *text, NSUInteger start,
    NSDictionary *references, NSUInteger *endOut, NSString **sourceOut,
    NSString **altOut)
{
    NSUInteger end;
    NSUInteger begin;
    NSUInteger depth;
    NSRange close;
    NSString *alt;
    NSString *source = nil;
    unichar ch;

    if (start + 2 > [text length] ||
        ![[text substringWithRange:NSMakeRange(start, 2)] isEqual:@"!["]) {
        return NO;
    }
    close = [text rangeOfString:@"]" options:0
        range:NSMakeRange(start + 2, [text length] - start - 2)];
    if (close.location == NSNotFound) {
        return NO;
    }
    alt = [text substringWithRange:
        NSMakeRange(start + 2, close.location - start - 2)];
    end = NSMaxRange(close);
    if (end < [text length] && [text characterAtIndex:end] == '(') {
        begin = ++end;
        depth = 1;
        while (end < [text length] && depth > 0) {
            ch = [text characterAtIndex:end];
            if (ch == '(') depth++;
            if (ch == ')') depth--;
            if (depth > 0) end++;
        }
        if (depth != 0) return NO;
        source = [[text substringWithRange:NSMakeRange(begin, end - begin)]
            stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        /* Accept angle-bracket destinations and optional image titles. */
        if ([source hasPrefix:@"<"]) {
            close = [source rangeOfString:@">"];
            if (close.location == NSNotFound) return NO;
            source = [source substringWithRange:
                NSMakeRange(1, close.location - 1)];
        } else {
            close = [source rangeOfCharacterFromSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (close.location != NSNotFound) {
                source = [source substringToIndex:close.location];
            }
        }
        end++;
    } else {
        NSString *key = alt;
        if (end < [text length] && [text characterAtIndex:end] == '[') {
            begin = end + 1;
            close = [text rangeOfString:@"]" options:0
                range:NSMakeRange(begin, [text length] - begin)];
            if (close.location == NSNotFound) return NO;
            if (close.location > begin) {
                key = [text substringWithRange:
                    NSMakeRange(begin, close.location - begin)];
            }
            end = NSMaxRange(close);
        }
        source = [references objectForKey:StepDownReferenceKey(key)];
    }
    if ([source length] == 0) return NO;
    *sourceOut = source;
    *altOut = alt;
    *endOut = end;
    return YES;
}

static void StepDownAppendInline(NSMutableAttributedString *target,
    NSString *text, NSFont *baseFont, NSURL *baseURL, CGFloat maxImageWidth,
    NSDictionary *references)
{
    NSUInteger i;
    NSUInteger length;
    NSRange close;
    NSUInteger imageEnd;
    NSString *chunk;
    NSString *plain;
    NSString *source;
    NSString *altText;
    NSFont *boldFont;
    NSFont *italicFont;
    NSFont *codeFont;
    NSColor *bodyColor;
    NSColor *codeColor;
    NSMutableAttributedString *piece;

    bodyColor = StepDownPreviewTextColor();
    codeColor = [NSColor colorWithCalibratedRed:0.58 green:0.12 blue:0.12 alpha:1.0];
    boldFont = StepDownFont([baseFont familyName], [baseFont pointSize], YES, NO);
    italicFont = StepDownFont([baseFont familyName], [baseFont pointSize], NO, YES);
    codeFont = [NSFont userFixedPitchFontOfSize:[baseFont pointSize] - 1.0];
    if (codeFont == nil) {
        codeFont = baseFont;
    }

    plain = text;
    length = [plain length];
    i = 0;
    while (i < length) {
        if ([plain characterAtIndex:i] == '!' &&
            StepDownExtractMarkdownImage(plain, i, references, &imageEnd,
                &source, &altText)) {
            StepDownAppendImage(target, source, altText, baseURL, baseFont,
                maxImageWidth);
            i = imageEnd;
            continue;
        }

        if ([plain characterAtIndex:i] == '<' && StepDownExtractHTMLImageTag(plain, i, &imageEnd, &source, &altText)) {
            StepDownAppendImage(target, source, altText, baseURL, baseFont, maxImageWidth);
            i = imageEnd;
            continue;
        }

        if ([plain characterAtIndex:i] == '`') {
            close = [plain rangeOfString:@"`" options:0 range:NSMakeRange(i + 1, length - i - 1)];
            if (close.location != NSNotFound) {
                chunk = [plain substringWithRange:NSMakeRange(i + 1, close.location - i - 1)];
                piece = [[[NSMutableAttributedString alloc] initWithString:chunk attributes:StepDownAttrs(codeFont, codeColor)] autorelease];
                [target appendAttributedString:piece];
                i = close.location + 1;
                continue;
            }
        }

        if ([plain characterAtIndex:i] == '[') {
            NSRange labelEnd;
            NSRange referenceEnd;
            NSString *label;
            NSString *key;
            NSUInteger end;
            NSURL *url;

            labelEnd = [plain rangeOfString:@"]" options:0
                range:NSMakeRange(i + 1, length - i - 1)];
            if (labelEnd.location != NSNotFound) {
                label = [plain substringWithRange:
                    NSMakeRange(i + 1, labelEnd.location - i - 1)];
                key = label;
                end = NSMaxRange(labelEnd);
                if (end < length && [plain characterAtIndex:end] == '[') {
                    referenceEnd = [plain rangeOfString:@"]" options:0
                        range:NSMakeRange(end + 1, length - end - 1)];
                    if (referenceEnd.location != NSNotFound) {
                        if (referenceEnd.location > end + 1) {
                            key = [plain substringWithRange:NSMakeRange(end + 1,
                                referenceEnd.location - end - 1)];
                        }
                        end = NSMaxRange(referenceEnd);
                    } else {
                        key = nil;
                    }
                } else if (end < length &&
                           [plain characterAtIndex:end] == '(') {
                    key = nil;
                }
                source = key != nil ? [references objectForKey:
                    StepDownReferenceKey(key)] : nil;
                url = source != nil ? [NSURL URLWithString:source
                    relativeToURL:baseURL] : nil;
                if (url != nil && [[url absoluteURL] scheme] != nil) {
                    piece = AUTORELEASE(
                        [[NSMutableAttributedString alloc] init]);
                    StepDownAppendInline(piece, label, baseFont, baseURL,
                        maxImageWidth, references);
                    StepDownStyleLink(piece, url);
                    [target appendAttributedString:piece];
                    i = end;
                    continue;
                }
            }
        }

        if ([plain characterAtIndex:i] == '[') {
            NSRange labelEnd;
            NSUInteger end;
            NSUInteger depth;
            NSURL *url;

            labelEnd = [plain rangeOfString:@"]" options:0
                range:NSMakeRange(i + 1, length - i - 1)];
            if (labelEnd.location != NSNotFound &&
                NSMaxRange(labelEnd) < length &&
                [plain characterAtIndex:NSMaxRange(labelEnd)] == '(') {
                labelEnd.length = 2;
                end = NSMaxRange(labelEnd);
                depth = 1;
                while (end < length && depth > 0) {
                    if ([plain characterAtIndex:end] == '(') {
                        depth++;
                    } else if ([plain characterAtIndex:end] == ')') {
                        depth--;
                    }
                    if (depth > 0) {
                        end++;
                    }
                }
                if (depth == 0) {
                    source = [plain substringWithRange:NSMakeRange(
                        NSMaxRange(labelEnd), end - NSMaxRange(labelEnd))];
                    source = [source stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
                    url = [source length] > 0 ?
                        [NSURL URLWithString:source relativeToURL:baseURL] : nil;
                    if (url != nil && [[url absoluteURL] scheme] != nil) {
                        chunk = [plain substringWithRange:NSMakeRange(i + 1,
                            labelEnd.location - i - 1)];
                        piece = AUTORELEASE(
                            [[NSMutableAttributedString alloc] init]);
                        StepDownAppendInline(piece, chunk, baseFont, baseURL,
                            maxImageWidth, references);
                        StepDownStyleLink(piece, url);
                        [target appendAttributedString:piece];
                        i = end + 1;
                        continue;
                    }
                }
            }
        }

        if (i + 1 < length && [plain characterAtIndex:i] == '*' && [plain characterAtIndex:i + 1] == '*') {
            close = [plain rangeOfString:@"**" options:0 range:NSMakeRange(i + 2, length - i - 2)];
            if (close.location != NSNotFound) {
                chunk = [plain substringWithRange:NSMakeRange(i + 2, close.location - i - 2)];
                piece = AUTORELEASE([[NSMutableAttributedString alloc] init]);
                StepDownAppendInline(piece, chunk, boldFont, baseURL,
                    maxImageWidth, references);
                [target appendAttributedString:piece];
                i = close.location + 2;
                continue;
            }
        }

        if ([plain characterAtIndex:i] == '*') {
            close = [plain rangeOfString:@"*" options:0 range:NSMakeRange(i + 1, length - i - 1)];
            if (close.location != NSNotFound) {
                chunk = [plain substringWithRange:NSMakeRange(i + 1, close.location - i - 1)];
                piece = AUTORELEASE([[NSMutableAttributedString alloc] init]);
                StepDownAppendInline(piece, chunk, italicFont, baseURL,
                    maxImageWidth, references);
                [target appendAttributedString:piece];
                i = close.location + 1;
                continue;
            }
        }

        chunk = [NSString stringWithFormat:@"%C", [plain characterAtIndex:i]];
        piece = [[[NSMutableAttributedString alloc] initWithString:chunk attributes:StepDownAttrs(baseFont, bodyColor)] autorelease];
        [target appendAttributedString:piece];
        i++;
    }
}

@implementation MarkdownRenderer

+ (NSAttributedString *)attributedStringFromMarkdown:(NSString *)markdown
{
    return [self attributedStringFromMarkdown:markdown baseURL:nil];
}

+ (NSAttributedString *)attributedStringFromMarkdown:(NSString *)markdown baseURL:(NSURL *)baseURL
{
    return [self attributedStringFromMarkdown:markdown baseURL:baseURL maxImageWidth:420.0];
}

+ (NSAttributedString *)attributedStringFromMarkdown:(NSString *)markdown baseURL:(NSURL *)baseURL maxImageWidth:(CGFloat)maxImageWidth
{
    NSMutableAttributedString *out;
    NSMutableDictionary *references;
    NSMutableIndexSet *definitionLines;
    NSArray *lines;
    NSUInteger i;
    NSUInteger count;
    NSUInteger headingLevel;
    NSUInteger markerLength;
    BOOL inCode;
    NSString *line;
    NSString *trimmed;
    NSString *content;
    NSString *prefix;
    NSFont *bodyFont;
    NSFont *headingFont;
    NSFont *codeFont;
    NSColor *bodyColor;
    NSColor *mutedColor;
    NSMutableAttributedString *piece;

    if (markdown == nil) {
        markdown = @"";
    }

    out = [[[NSMutableAttributedString alloc] init] autorelease];
    lines = [markdown componentsSeparatedByString:@"\n"];
    bodyFont = [NSFont userFontOfSize:13.0];
    if (bodyFont == nil) {
        bodyFont = [NSFont systemFontOfSize:13.0];
    }
    codeFont = [NSFont userFixedPitchFontOfSize:12.0];
    if (codeFont == nil) {
        codeFont = bodyFont;
    }
    bodyColor = StepDownPreviewTextColor();
    mutedColor = StepDownPreviewMutedTextColor();
    inCode = NO;
    count = [lines count];
    references = [NSMutableDictionary dictionary];
    definitionLines = [NSMutableIndexSet indexSet];
    for (i = 0; i < count; i++) {
        trimmed = StepDownTrimLeft([lines objectAtIndex:i]);
        if (StepDownHasPrefix(trimmed, @"```")) {
            inCode = !inCode;
        } else if (!inCode && StepDownReadReference(trimmed, references)) {
            [definitionLines addIndex:i];
        }
    }
    inCode = NO;

    for (i = 0; i < count; i++) {
        NSUInteger separatorIndex;
        NSUInteger rowIndex;
        NSMutableArray *rawRows;
        NSArray *headerCells;
        NSArray *rowCells;
        NSArray *normalizedRow;
        NSMutableArray *normalizedRows;
        NSUInteger columnCount;

        if ([definitionLines containsIndex:i]) {
            continue;
        }
        line = [lines objectAtIndex:i];
        trimmed = StepDownTrimLeft(line);

        if (StepDownHasPrefix(trimmed, @"```")) {
            inCode = !inCode;
            continue;
        }

        if (inCode) {
            piece = [[[NSMutableAttributedString alloc] initWithString:
                [NSString stringWithFormat:@"%@\n", line]
                attributes:StepDownAttrs(codeFont, bodyColor)] autorelease];
            [out appendAttributedString:piece];
            continue;
        }

        if (StepDownLineHasPipe(trimmed)) {
            separatorIndex = i + 1;
            while (separatorIndex < count) {
                NSString *candidate;

                candidate = StepDownTrimLeft([lines objectAtIndex:separatorIndex]);
                if ([candidate length] == 0) {
                    separatorIndex++;
                    continue;
                }
                break;
            }

            if (separatorIndex < count) {
                NSString *separatorLine;

                separatorLine = StepDownTrimLeft([lines objectAtIndex:separatorIndex]);
                if (StepDownIsTableSeparatorLine(separatorLine)) {
                    rawRows = [NSMutableArray array];
                    headerCells = StepDownTableCellsFromLine(trimmed);
                    columnCount = [headerCells count];
                    if (columnCount > 0) {
                        [rawRows addObject:headerCells];

                        rowIndex = separatorIndex + 1;
                        while (rowIndex < count) {
                            NSString *rowLine;

                            rowLine = StepDownTrimLeft([lines objectAtIndex:rowIndex]);
                            if ([rowLine length] == 0) {
                                rowIndex++;
                                continue;
                            }
                            if (!StepDownLineHasPipe(rowLine) || StepDownIsTableSeparatorLine(rowLine)) {
                                break;
                            }

                            rowCells = StepDownTableCellsFromLine(rowLine);
                            if ([rowCells count] > columnCount) {
                                columnCount = [rowCells count];
                            }
                            [rawRows addObject:rowCells];
                            rowIndex++;
                        }

                        normalizedRows = [NSMutableArray arrayWithCapacity:[rawRows count]];
                        for (rowIndex = 0; rowIndex < [rawRows count]; rowIndex++) {
                            normalizedRow = StepDownNormalizeTableRow([rawRows objectAtIndex:rowIndex], columnCount);
                            [normalizedRows addObject:normalizedRow];
                        }

                        StepDownAppendTable(out, normalizedRows, codeFont, bodyColor);
                        i = separatorIndex;
                        while (i + 1 < count) {
                            NSString *nextLine;

                            nextLine = StepDownTrimLeft([lines objectAtIndex:i + 1]);
                            if ([nextLine length] == 0) {
                                i++;
                                continue;
                            }
                            if (!StepDownLineHasPipe(nextLine) || StepDownIsTableSeparatorLine(nextLine)) {
                                break;
                            }
                            i++;
                        }
                        continue;
                    }
                }
            }
        }

        if ([trimmed length] == 0) {
            piece = [[[NSMutableAttributedString alloc] initWithString:@"\n"
                attributes:StepDownAttrs(bodyFont, bodyColor)] autorelease];
            [out appendAttributedString:piece];
            continue;
        }

        if (StepDownIsRule(trimmed)) {
            piece = [[[NSMutableAttributedString alloc] initWithString:@"------------------------------\n"
                attributes:StepDownAttrs(codeFont, mutedColor)] autorelease];
            [out appendAttributedString:piece];
            continue;
        }

        headingLevel = 0;
        while (headingLevel < [trimmed length] &&
               headingLevel < 6 &&
               [trimmed characterAtIndex:headingLevel] == '#') {
            headingLevel++;
        }

        if (headingLevel > 0 &&
            headingLevel < [trimmed length] &&
            [trimmed characterAtIndex:headingLevel] == ' ') {
            content = [trimmed substringFromIndex:headingLevel + 1];
            headingFont = StepDownFont(@"Helvetica", 25.0 - (CGFloat)(headingLevel * 2), YES, NO);
            StepDownAppendInline(out, content, headingFont, baseURL,
                maxImageWidth, references);
            piece = [[[NSMutableAttributedString alloc] initWithString:@"\n"
                attributes:StepDownAttrs(bodyFont, bodyColor)] autorelease];
            [out appendAttributedString:piece];
            continue;
        }

        if (StepDownHasPrefix(trimmed, @"> ")) {
            content = [trimmed substringFromIndex:2];
            prefix = @"| ";
            piece = [[[NSMutableAttributedString alloc] initWithString:prefix
                attributes:StepDownAttrs(codeFont, mutedColor)] autorelease];
            [out appendAttributedString:piece];
            StepDownAppendInline(out, content, bodyFont, baseURL,
                maxImageWidth, references);
            piece = [[[NSMutableAttributedString alloc] initWithString:@"\n"
                attributes:StepDownAttrs(bodyFont, bodyColor)] autorelease];
            [out appendAttributedString:piece];
            continue;
        }

        if (StepDownHasPrefix(trimmed, @"- ") ||
            StepDownHasPrefix(trimmed, @"* ") ||
            StepDownHasPrefix(trimmed, @"+ ")) {
            content = [trimmed substringFromIndex:2];
            piece = [[[NSMutableAttributedString alloc] initWithString:@"  - "
                attributes:StepDownAttrs(bodyFont, bodyColor)] autorelease];
            [out appendAttributedString:piece];
            StepDownAppendInline(out, content, bodyFont, baseURL,
                maxImageWidth, references);
            piece = [[[NSMutableAttributedString alloc] initWithString:@"\n"
                attributes:StepDownAttrs(bodyFont, bodyColor)] autorelease];
            [out appendAttributedString:piece];
            continue;
        }

        if (StepDownOrderedMarkerLength(trimmed, &markerLength)) {
            content = [trimmed substringFromIndex:markerLength];
            piece = [[[NSMutableAttributedString alloc] initWithString:
                [NSString stringWithFormat:@"  %@ ", [trimmed substringToIndex:markerLength]]
                attributes:StepDownAttrs(bodyFont, bodyColor)] autorelease];
            [out appendAttributedString:piece];
            StepDownAppendInline(out, content, bodyFont, baseURL,
                maxImageWidth, references);
            piece = [[[NSMutableAttributedString alloc] initWithString:@"\n"
                attributes:StepDownAttrs(bodyFont, bodyColor)] autorelease];
            [out appendAttributedString:piece];
            continue;
        }

        StepDownAppendInline(out, trimmed, bodyFont, baseURL,
            maxImageWidth, references);
        piece = [[[NSMutableAttributedString alloc] initWithString:@"\n"
            attributes:StepDownAttrs(bodyFont, bodyColor)] autorelease];
        [out appendAttributedString:piece];
    }

    return out;
}

@end
