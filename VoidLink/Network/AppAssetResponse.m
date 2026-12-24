//
//  AppAssetResponse.m
//  Moonlight
//
//  Created by Diego Waxemberg on 2/1/15.
//  Copyright (c) 2015 Moonlight Stream. All rights reserved.
//

#import "AppAssetResponse.h"
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#endif

@implementation AppAssetResponse
@synthesize data, statusCode, statusMessage;

- (void)populateWithData:(NSData *)imageData {
    self.data = imageData;
    self.statusMessage = @"App asset has no status message";
    self.statusCode = -1;
}
#if TARGET_OS_OSX
- (NSImage*) getImage {
    return [[NSImage alloc] initWithData:self.data];
}
#else
- (UIImage*) getImage {
    return [[UIImage alloc] initWithData:self.data];
}
#endif

@end
