/**
 * Copyright (c) 2026, Evgeniy Morozov
 * All rights reserved.
 * This source code is licensed under the BSD-style license found in the
 * LICENSE file in the root directory of this source tree.
 */

#include <AppKit/AppKit.h>
#include <rt_window.h>

#import <Cocoa/Cocoa.h>
#include <stdint.h>
#import <Foundation/Foundation.h>

@interface RTWindowDelegate : NSObject <NSWindowDelegate>
@property(nonatomic) bool closed;
@end

@implementation RTWindowDelegate
- (void)windowWillClose:(NSNotification *)note
{
    self.closed = true;
}
@end

struct rt_window_s
{
    NSWindow *window;
    NSImageView *view;
    RTWindowDelegate *delegate;
};

static bool rt_process_events(rt_window_t *window, NSDate *block_until);

static CGImageRef convert_colour_to_bitmap(rt_window_t *window, const colour_t *image, size_t width, size_t height,
                                           size_t samples_per_pixel);

rt_window_t *rt_window_init(const char *window_title, size_t width, size_t height)
{
    @autoreleasepool
    {
        rt_window_t *w = calloc(1, sizeof(rt_window_t));
        if (NULL == w)
        {
            return NULL;
        }

        [NSApplication sharedApplication];
        // Enable the menubar
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        // Construct the menubar
        id menubar = [NSMenu new];
        id appMenuItem = [NSMenuItem new];
        [menubar addItem:appMenuItem];
        [NSApp setMainMenu:menubar];
        id appMenu = [NSMenu new];
        // Add Quit item to the menu
        id appName = [NSString stringWithUTF8String:window_title];
        id quitTitle = [@"Quit " stringByAppendingString:appName];
        id quitMenuItem = [[NSMenuItem alloc] initWithTitle:quitTitle action:@selector(terminate:) keyEquivalent:@"q"];
        [appMenu addItem:quitMenuItem];
        [appMenuItem setSubmenu:appMenu];
        [NSApp finishLaunching];

        // Create a window and activate teh application
        NSWindowStyleMask style_mask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
        w->window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, (CGFloat)width, (CGFloat)height)
                                                styleMask:style_mask
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO]; // probably want defer yes
        w->window.releasedWhenClosed = NO;
        [w->window setTitle:appName];
        [w->window center];

        w->delegate = [RTWindowDelegate new];
        w->window.delegate = w->delegate;

        w->view = [[NSImageView alloc] init];
        w->window.contentView = w->view;
        w->view.imageScaling = NSImageScaleProportionallyUpOrDown;

        return w;
    }
}

bool rt_window_show(rt_window_t *window)
{
    if (NULL == window || NULL == window->window)
    {
        return false;
    }
    @autoreleasepool
    {
        [window->window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];

        return rt_process_events(window, nil);
    }
}

void rt_window_process(rt_window_t *window)
{
    if (NULL == window || NULL == window->window || window->delegate.closed)
    {
        return;
    }

    rt_process_events(window, [NSDate distantFuture]);
}

void rt_window_close(rt_window_t *window)
{
    if (NULL == window)
    {
        return;
    }

    @autoreleasepool
    {
        window->window.delegate = nil;
        [window->window close];
        window->view = nil;
        window->window = nil;
        window->delegate = nil;
    }
    free(window);
}

bool rt_window_display_image(rt_window_t *window, colour_t *image, size_t width, size_t height,
                             size_t samples_per_pixel)
{
    if (NULL == image || NULL == window || NULL == window->window || window->delegate.closed)
    {
        return false;
    }

    @autoreleasepool
    {
        CGImageRef bitmap = convert_colour_to_bitmap(window, image, width, height, samples_per_pixel);

        id display_image = [[NSImage alloc] initWithCGImage:bitmap size:NSMakeSize((CGFloat)width, (CGFloat)height)];
        CGImageRelease(bitmap);

        window->view.image = display_image;
        [window->view displayIfNeeded];

        return rt_process_events(window, nil);
    }
}

static bool rt_process_events(rt_window_t *window, NSDate *block_until)
{
    for (;;)
    {
        @autoreleasepool
        {
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny
                                            untilDate:block_until
                                               inMode:NSDefaultRunLoopMode
                                              dequeue:YES];
            if (nil == e)
                break;
            [NSApp sendEvent:e];

            if (window->delegate.closed)
                break;
        }
    }
    return !window->delegate.closed;
}

static CGImageRef convert_colour_to_bitmap(rt_window_t *window, const colour_t *image, size_t width, size_t height,
                                           size_t samples_per_pixel)
{
    uint32_t *pixel_data = calloc(width * height, sizeof(uint32_t));

    if (NULL == pixel_data)
    {
        return NULL;
    }

    for (size_t y = 0; y < height; y++)
    {
        for (size_t x = 0; x < width; x++)
        {
            int r, g, b;
            rt_convert_to_rgb(image[(height - y - 1) * width + x], samples_per_pixel, &r, &g, &b);
            pixel_data[y * width + x] = (r << 16) | (g << 8) | b;
        }
    }

    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(pixel_data, width, height, 8, 4 * width, colorSpace,
                                             kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(colorSpace);

    CGImageRef bitmap = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    free(pixel_data);

    return bitmap;
}
