//
//  LumaMacMetalView.h
//  Luma macOS
//

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>

@class TemporarySettings;

NS_ASSUME_NONNULL_BEGIN

@interface LumaMacMetalView : NSView

@property (nonatomic, readonly, nullable) CAMetalLayer *metalLayer;
@property (nonatomic, copy, nullable) void (^onFirstFrameRendered)(void);

- (instancetype)initWithFrame:(NSRect)frameRect
                    framerate:(float)framerate
                     settings:(TemporarySettings *)settings;

- (void)pauseRendering;
- (void)resumeRendering;
- (void)shutdown;

@end

NS_ASSUME_NONNULL_END
