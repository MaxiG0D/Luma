//
//  LumaMacMetalView.m
//  Luma macOS
//

#import "LumaMacMetalView.h"
#import "FrameQueue.h"
#import "MetalVideoRenderer.h"
#import "VoidLink-Swift.h"

@implementation LumaMacMetalView {
    FrameQueue *_frameQueue;
    float _framerate;
    TemporarySettings *_settings;
    MetalVideoRenderer *_renderer;
    NSThread *_renderThread;
    CADisplayLink *_displayLink;
    BOOL _frameSlotAcquired;
    BOOL _isShutDown;
}

- (instancetype)initWithFrame:(NSRect)frameRect
                    framerate:(float)framerate
                     settings:(TemporarySettings *)settings {
    self = [super initWithFrame:frameRect];
    if (self) {
        _frameQueue = [FrameQueue sharedInstance];
        _framerate = MAX(framerate, 1.0f);
        _settings = settings;
        _isShutDown = NO;

        self.wantsLayer = YES;
        self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawDuringViewResize;

        CAMetalLayer *metalLayer = (CAMetalLayer *)self.layer;
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device && metalLayer) {
            metalLayer.device = device;
            MTLPixelFormat pixelFormat = settings.enableHdr ? MTLPixelFormatRGBA16Float : MTLPixelFormatBGRA8Unorm;
            _renderer = [[MetalVideoRenderer alloc] initWithMetalDevice:device
                                                   drawablePixelFormat:pixelFormat
                                                              settings:settings];
            _renderer.onFirstFrameRendered = _onFirstFrameRendered;
            metalLayer.pixelFormat = _renderer.colorPixelFormat;
            metalLayer.maximumDrawableCount = 3;
            metalLayer.displaySyncEnabled = YES;
            metalLayer.framebufferOnly = YES;
            if (settings.enableHdr) {
                metalLayer.wantsExtendedDynamicRangeContent = YES;
            }
        } else {
            Log(LOG_E, @"[LumaMacMetalView] Metal device or layer unavailable");
        }
    }
    return self;
}

- (CALayer *)makeBackingLayer {
    return [CAMetalLayer layer];
}

- (CAMetalLayer *)metalLayer {
    return (CAMetalLayer *)self.layer;
}

- (void)setOnFirstFrameRendered:(void (^)(void))onFirstFrameRendered {
    _onFirstFrameRendered = [onFirstFrameRendered copy];
    _renderer.onFirstFrameRendered = _onFirstFrameRendered;
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (!self.window) {
        [self stopRenderLoop];
        return;
    }
    [self updateDrawableSize];
    [self startDisplayLinkIfNeeded];
    [self startRenderLoopIfNeeded];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self updateDrawableSize];
}

- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];
    [self updateDrawableSize];
}

- (void)layout {
    [super layout];
    [self updateDrawableSize];
}

- (void)updateDrawableSize {
    CAMetalLayer *metalLayer = self.metalLayer;
    if (!metalLayer) return;
    CGFloat scale = self.window.backingScaleFactor ?: NSScreen.mainScreen.backingScaleFactor ?: 2.0;
    metalLayer.contentsScale = scale;
    CGSize backingSize = [self convertSizeToBacking:self.bounds.size];
    if (backingSize.width <= 0 || backingSize.height <= 0) return;
    metalLayer.drawableSize = backingSize;
    [_renderer drawableResize:backingSize];
}

- (void)startDisplayLinkIfNeeded {
    if (_displayLink || _isShutDown) return;
    CADisplayLink *link = [self displayLinkWithTarget:self selector:@selector(displayLinkHandler:)];
    if (!link && NSScreen.mainScreen) {
        link = [NSScreen.mainScreen displayLinkWithTarget:self selector:@selector(displayLinkHandler:)];
    }
    if (link) {
        link.preferredFrameRateRange = CAFrameRateRangeMake(_framerate, _framerate, _framerate);
        [link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        _displayLink = link;
    }
}

- (void)displayLinkHandler:(CADisplayLink *)link {
    // Keeps ProMotion macOS displays running at target refresh rate while the render thread submits drawables.
}

- (void)startRenderLoopIfNeeded {
    if (_renderThread || !_renderer || !self.metalLayer || _isShutDown) return;
    _renderer.isStopping = NO;
    __weak LumaMacMetalView *weakSelf = self;
    _renderThread = [[NSThread alloc] initWithBlock:^{
        while (![NSThread currentThread].isCancelled) {
            @autoreleasepool {
                LumaMacMetalView *strongSelf = weakSelf;
                if (!strongSelf) break;
                CAMetalLayer *layer = strongSelf.metalLayer;
                if (!layer) break;
                [strongSelf waitToRenderTo:layer];
                [strongSelf renderTo:layer];
            }
        }
        Log(LOG_I, @"[LumaMacMetalView] renderThread exiting");
    }];
    _renderThread.name = @"LumaMacMetalVideoRenderer";
    _renderThread.qualityOfService = NSQualityOfServiceUserInteractive;
    [_renderThread start];
}

- (void)stopRenderLoop {
    if (_displayLink) {
        [_displayLink invalidate];
        _displayLink = nil;
    }
    if (_renderer) {
        _renderer.isStopping = YES;
    }
    if (_renderThread) {
        [_renderThread cancel];
        CFTimeInterval deadline = CACurrentMediaTime() + 1.0;
        while (!_renderThread.isFinished && CACurrentMediaTime() < deadline) {
            usleep(100);
        }
        _renderThread = nil;
    }
}

- (void)waitToRenderTo:(CAMetalLayer *)layer {
    MetalVideoRenderer *renderer = _renderer;
    if (!renderer || renderer.isStopping) {
        _frameSlotAcquired = NO;
        return;
    }
    _frameSlotAcquired = [renderer waitToRenderTo:layer];
    if (_frameSlotAcquired) {
        [_frameQueue waitForEnqueue];
    }
}

- (void)renderTo:(CAMetalLayer *)layer {
    if (!_frameSlotAcquired) return;
    MetalVideoRenderer *renderer = _renderer;
    if (!renderer) return;
    CFTimeInterval timeout = (1.0f / _framerate) - renderer.averageGPUTime;
    Frame *frame = [_frameQueue dequeueWithTimeoutSync:timeout];
    if (!renderer.isStopping) {
        if (frame) {
            [renderer renderFrame:frame toLayer:layer];
        } else {
            dispatch_semaphore_signal([renderer inFlightSemaphore]);
        }
    } else {
        dispatch_semaphore_signal([renderer inFlightSemaphore]);
        usleep(100000);
    }
}

- (void)pauseRendering {
    _displayLink.paused = YES;
    _renderer.isStopping = YES;
}

- (void)resumeRendering {
    _renderer.isStopping = NO;
    _displayLink.paused = NO;
}

- (void)shutdown {
    _isShutDown = YES;
    [self stopRenderLoop];
    if (_renderer) {
        [_renderer shutdown];
        _renderer = nil;
    }
}

- (void)dealloc {
    [self shutdown];
}

@end
