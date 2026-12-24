//
//  AppManager.h
//  Moonlight
//
//  Created by Diego Waxemberg on 10/25/14.
//  Copyright (c) 2014 Moonlight Stream. All rights reserved.
//

#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
typedef NSImage VLPlatformImage;
#else
#import <UIKit/UIKit.h>
typedef UIImage VLPlatformImage;
#endif
#import "TemporaryApp.h"
#import "HttpManager.h"
#import "TemporaryHost.h"

@protocol AppAssetCallback <NSObject>

- (void) receivedAssetForApp:(TemporaryApp*)app;

@end

@interface AppAssetManager : NSObject

- (id) initWithCallback:(id<AppAssetCallback>)callback;
- (void) retrieveAssetsFromHost:(TemporaryHost*)host;
- (void) stopRetrieving;
+ (NSString*) boxArtPathForApp:(TemporaryApp*)app;
+ (nullable VLPlatformImage*)loadBoxArtForApp:(TemporaryApp*)app NS_SWIFT_NAME(loadBoxArt(for:));

@end
