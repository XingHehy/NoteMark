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

static BOOL writeARGB(NSString *pngPath, NSString *outputPath) {
    NSBitmapImageRep *bitmap = [NSBitmapImageRep imageRepWithData:[NSData dataWithContentsOfFile:pngPath]];
    if (!bitmap) return NO;
    NSInteger count = bitmap.pixelsWide * bitmap.pixelsHigh;
    NSMutableData *data = [NSMutableData dataWithLength:count * 4];
    uint8_t *bytes = data.mutableBytes;
    for (NSInteger y = 0; y < bitmap.pixelsHigh; y++) {
        for (NSInteger x = 0; x < bitmap.pixelsWide; x++) {
            // Legacy ARGB ICNS representations are interpreted in Generic RGB.
            NSColor *color = [[bitmap colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace genericRGBColorSpace]];
            NSInteger index = y * bitmap.pixelsWide + x;
            bytes[index] = lround(color.alphaComponent * 255);
            bytes[count + index] = lround(color.redComponent * color.alphaComponent * 255);
            bytes[count * 2 + index] = lround(color.greenComponent * color.alphaComponent * 255);
            bytes[count * 3 + index] = lround(color.blueComponent * color.alphaComponent * 255);
        }
    }
    return [data writeToFile:outputPath atomically:YES];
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
        NSString *argbPath = [iconsetPath stringByAppendingString:@".argb"];
        [[NSFileManager defaultManager] createDirectoryAtPath:argbPath withIntermediateDirectories:YES attributes:nil error:nil];
        for (NSNumber *size in @[@16, @32]) {
            NSString *png = [iconsetPath stringByAppendingPathComponent:[NSString stringWithFormat:@"icon_%@x%@.png", size, size]];
            NSString *raw = [argbPath stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.argb", size]];
            if (!writeARGB(png, raw)) return 5;
        }
    }
    return 0;
}
