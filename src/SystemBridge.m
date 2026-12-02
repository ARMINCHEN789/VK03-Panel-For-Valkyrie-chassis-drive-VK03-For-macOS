#import "SystemBridge.h"
#import <dlfcn.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/hidsystem/ev_keymap.h>

typedef void (*MediaInfoFunction)(dispatch_queue_t,void (^)(NSDictionary *));
typedef void (*MediaPlayingFunction)(dispatch_queue_t,void (^)(bool));
typedef bool (*MediaCommandFunction)(int,id);
typedef void (*LockFunction)(void);
static MediaInfoFunction infoFunction;
static MediaPlayingFunction playingFunction;
static MediaCommandFunction commandFunction;
static LockFunction lockFunction;

static void loadSystemFunctions(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *media=dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",RTLD_NOW|RTLD_LOCAL);
        if(media) {
            infoFunction=(MediaInfoFunction)dlsym(media,"MRMediaRemoteGetNowPlayingInfo");
            playingFunction=(MediaPlayingFunction)dlsym(media,"MRMediaRemoteGetNowPlayingApplicationIsPlaying");
            commandFunction=(MediaCommandFunction)dlsym(media,"MRMediaRemoteSendCommand");
        }
        void *login=dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/A/login",RTLD_NOW|RTLD_LOCAL);
        if(login) lockFunction=(LockFunction)dlsym(login,"SACLockScreenImmediate");
    });
}
void VKReadMedia(void (^completion)(NSDictionary *,BOOL)) {
    loadSystemFunctions();
    if(!infoFunction || !playingFunction) { completion(nil,NO);return; }
    __block NSDictionary *information=nil;
    __block BOOL playing=NO;
    dispatch_group_t group=dispatch_group_create();
    dispatch_group_enter(group);
    infoFunction(dispatch_get_main_queue(),^(NSDictionary *value) { information=value;dispatch_group_leave(group); });
    dispatch_group_enter(group);
    playingFunction(dispatch_get_main_queue(),^(bool value) { playing=value;dispatch_group_leave(group); });
    dispatch_group_notify(group,dispatch_get_main_queue(),^{ completion(information,playing); });
}
BOOL VKSendMediaCommand(int command) {
    loadSystemFunctions();
    // Only playback controls are exposed to the touch UI.
    if(command!=2 && command!=4 && command!=5) return NO;
    return commandFunction ? commandFunction(command,nil) : NO;
}
// Post a real hardware media key. Audirvana listens to these even when it does
// not publish Now Playing metadata, and no Automation/TCC permission is needed.
static void VKPostMediaKeyState(int key, int state) {
    NSEvent *event = [NSEvent otherEventWithType:NSEventTypeSystemDefined
        location:NSZeroPoint modifierFlags:0xa00
        timestamp:[[NSProcessInfo processInfo] systemUptime]
        windowNumber:0 context:nil subtype:NX_SUBTYPE_AUX_CONTROL_BUTTONS
        data1:(key << 16) | (state << 8) data2:-1];
    CGEventRef cg = [event CGEvent];
    if (cg) CGEventPost(kCGHIDEventTap, cg);
}
BOOL VKSendMediaKey(int command) {
    int key;
    switch (command) {
        case 2: key = NX_KEYTYPE_PLAY; break;
        case 4: key = NX_KEYTYPE_NEXT; break;
        case 5: key = NX_KEYTYPE_PREVIOUS; break;
        // Volume keys: used as a secondary nudge for Audirvana's software gain
        // and as a fallback when its local UPnP service is unreachable.
        case 32: key = NX_KEYTYPE_MUTE; break;
        case 33: key = NX_KEYTYPE_SOUND_DOWN; break;
        case 34: key = NX_KEYTYPE_SOUND_UP; break;
        default: return NO;
    }
    VKPostMediaKeyState(key, 0xA); // key down
    VKPostMediaKeyState(key, 0xB); // key up
    return YES;
}
BOOL VKCanLockScreen(void) { loadSystemFunctions();return lockFunction!=NULL; }
BOOL VKLockScreen(void) { loadSystemFunctions();if(!lockFunction)return NO;lockFunction();return YES; }
