#import <AppKit/AppKit.h>

static BOOL writePNG(NSImage *source, NSString *path, NSInteger pixels) {
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:pixels pixelsHigh:pixels
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    if (!bitmap) return NO;

    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    [NSGraphicsContext setCurrentContext:context];
    context.shouldAntialias = YES;
    context.imageInterpolation = NSImageInterpolationHigh;
    [[NSColor clearColor] setFill];
    NSRectFillUsingOperation(NSMakeRect(0, 0, pixels, pixels), NSCompositingOperationCopy);
    [source drawInRect:NSMakeRect(0, 0, pixels, pixels)
              fromRect:NSZeroRect
             operation:NSCompositingOperationSourceOver
              fraction:1];
    [context flushGraphics];
    [NSGraphicsContext restoreGraphicsState];

    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [png writeToFile:path atomically:YES];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 6) return 1;
        NSString *sourcePath = [NSString stringWithUTF8String:argv[1]];
        NSString *previewPath = [NSString stringWithUTF8String:argv[2]];
        NSString *iconsetPath = [NSString stringWithUTF8String:argv[3]];
        NSString *menuSourcePath = [NSString stringWithUTF8String:argv[4]];
        NSString *menuOutputPath = [NSString stringWithUTF8String:argv[5]];
        NSImage *source = [[NSImage alloc] initWithContentsOfFile:sourcePath];
        NSImage *menuSource = [[NSImage alloc] initWithContentsOfFile:menuSourcePath];
        if (!source || !menuSource) return 2;
        if (!writePNG(source, previewPath, 1024) || !writePNG(menuSource, menuOutputPath, 36)) {
            return 3;
        }

        int sizes[] = {16, 32, 128, 256, 512};
        for (int index = 0; index < 5; index++) {
            for (int scale = 1; scale <= 2; scale++) {
                int base = sizes[index];
                NSString *suffix = scale == 2 ? @"@2x" : @"";
                NSString *name = [NSString stringWithFormat:@"icon_%dx%d%@.png", base, base, suffix];
                NSString *path = [iconsetPath stringByAppendingPathComponent:name];
                if (!writePNG(source, path, base * scale)) return 4;
            }
        }
    }
    return 0;
}
