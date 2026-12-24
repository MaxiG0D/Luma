//
//  LumaMac-Bridging-Header.h
//  Luma macOS
//

#include <Limelight.h>
#import <AppKit/AppKit.h>
#import "HttpManager.h"
#import "HttpRequest.h"
#import "HttpResponse.h"
#import "ServerInfoResponse.h"
#import "AppListResponse.h"
#import "DiscoveryManager.h"
#import "PairManager.h"
#import "WakeOnLanManager.h"
#import "ConnectionHelper.h"
#import "AppAssetManager.h"
#import "AppAssetResponse.h"
#import "CryptoManager.h"
#import "IdManager.h"
#import "TemporaryHost.h"
#import "TemporaryApp.h"
#import "Settings+CoreDataClass.h"
#import "Host+CoreDataClass.h"
#import "App+CoreDataClass.h"

static const int32_t VL_AUDIO_CONFIG_STEREO = AUDIO_CONFIGURATION_STEREO;
static const int32_t VL_AUDIO_CONFIG_51_SURROUND = AUDIO_CONFIGURATION_51_SURROUND;
static const int32_t VL_AUDIO_CONFIG_71_SURROUND = AUDIO_CONFIGURATION_71_SURROUND;

static inline NSManagedObject * _Nonnull VLCreateHostEntity(NSManagedObjectContext * _Nonnull ctx) {
    return [[Host alloc] initWithEntity:[NSEntityDescription entityForName:@"Host" inManagedObjectContext:ctx]
         insertIntoManagedObjectContext:ctx];
}

static inline void VLPropagateHostChanges(TemporaryHost * _Nonnull temp, NSManagedObject * _Nonnull record) {
    [temp propagateChangesToParent:(Host *)record];
}

static inline TemporaryHost * _Nonnull VLMakeTemporaryHostFromRecord(NSManagedObject * _Nonnull record) {
    return [[TemporaryHost alloc] initFromHost:(Host *)record];
}
#import "StreamConfiguration.h"
#import "StreamManager.h"
#import "Connection.h"
#import "ConnectionCallbacks.h"
#import "VideoDecoderRenderer.h"
#import "MetalVideoRenderer.h"
#import "LumaMacMetalView.h"
#import "Frame.h"
#import "FrameQueue.h"
#import "BandwidthTracker.h"
#import "Plot.h"
#import "ImGuiPlots.h"
#import "Utils.h"
#import "LocalizationHelper.h"
#import "Logger.h"
#import "opus.h"
#import "opus_defines.h"
