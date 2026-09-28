#import <AppKit/AppKit.h>

static NSColor *color(CGFloat red, CGFloat green, CGFloat blue) {
    return [NSColor colorWithSRGBRed:red / 255.0 green:green / 255.0 blue:blue / 255.0 alpha:1];
}

static void drawIcon(void) {
    NSRect canvas = NSMakeRect(0, 0, 1024, 1024);
    [[NSColor clearColor] setFill];
    NSRectFillUsingOperation(canvas, NSCompositingOperationCopy);

    NSBezierPath *page = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(100, 90, 824, 844)
                                                       xRadius:88 yRadius:88];
    [NSGraphicsContext saveGraphicsState];
    [page addClip];

    [color(255, 226, 126) setFill];
    NSRectFill(NSMakeRect(100, 90, 824, 844));
    [color(255, 252, 246) setFill];
    NSRectFill(NSMakeRect(100, 90, 824, 641));

    // The folded corner is part of the note, not a shadow outside its silhouette.
    NSBezierPath *fold = [NSBezierPath bezierPath];
    [fold moveToPoint:NSMakePoint(766, 934)];
    [fold lineToPoint:NSMakePoint(924, 776)];
    [fold lineToPoint:NSMakePoint(852, 776)];
    [fold curveToPoint:NSMakePoint(766, 862)
        controlPoint1:NSMakePoint(804, 776) controlPoint2:NSMakePoint(766, 814)];
    [fold closePath];
    [color(255, 253, 249) setFill];
    [fold fill];

    NSColor *ink = color(214, 209, 201);
    [ink setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(190, 606, 550, 42)
                                    xRadius:21 yRadius:21] fill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(190, 502, 330, 42)
                                    xRadius:21 yRadius:21] fill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(190, 398, 245, 42)
                                    xRadius:21 yRadius:21] fill];

    [ink setStroke];
    NSBezierPath *hash = [NSBezierPath bezierPath];
    hash.lineWidth = 52;
    hash.lineCapStyle = NSLineCapStyleRound;
    [hash moveToPoint:NSMakePoint(635, 237)];
    [hash lineToPoint:NSMakePoint(701, 500)];
    [hash moveToPoint:NSMakePoint(761, 237)];
    [hash lineToPoint:NSMakePoint(827, 500)];
    [hash moveToPoint:NSMakePoint(603, 324)];
    [hash lineToPoint:NSMakePoint(838, 324)];
    [hash moveToPoint:NSMakePoint(628, 420)];
    [hash lineToPoint:NSMakePoint(863, 420)];
    [hash stroke];

    [NSGraphicsContext restoreGraphicsState];

    [color(238, 228, 209) setStroke];
    page.lineWidth = 2;
    [page stroke];
}

static BOOL writeIcon(NSString *path, int pixels) {
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:pixels pixelsHigh:pixels
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    if (!bitmap) return NO;

    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    [NSGraphicsContext setCurrentContext:context];
    context.shouldAntialias = YES;
    NSAffineTransform *scale = [NSAffineTransform transform];
    [scale scaleBy:(CGFloat)pixels / 1024.0];
    [scale concat];
    drawIcon();
    [context flushGraphics];
    [NSGraphicsContext restoreGraphicsState];

    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [png writeToFile:path atomically:YES];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 3) return 1;
        NSString *sourcePath = [NSString stringWithUTF8String:argv[1]];
        NSString *outputPath = [NSString stringWithUTF8String:argv[2]];
        if (!writeIcon(sourcePath, 1024)) return 2;

        int sizes[] = {16, 32, 128, 256, 512};
        for (int index = 0; index < 5; index++) {
            for (int scale = 1; scale <= 2; scale++) {
                int base = sizes[index];
                NSString *suffix = scale == 2 ? @"@2x" : @"";
                NSString *name = [NSString stringWithFormat:@"icon_%dx%d%@.png", base, base, suffix];
                if (!writeIcon([outputPath stringByAppendingPathComponent:name], base * scale)) {
                    return 3;
                }
            }
        }
    }
    return 0;
}
