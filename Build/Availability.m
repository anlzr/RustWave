#import <Foundation/NSProcessInfo.h>
// The Linux toolchain has no Darwin compiler-rt. This target runs on physical iPhones only.
__attribute__((visibility("hidden")))
int __isPlatformVersionAtLeast(unsigned platform, unsigned major, unsigned minor, unsigned patch) {
    if (platform != 2) return 0;
    NSOperatingSystemVersion required = {major, minor, patch};
    return [[NSProcessInfo processInfo] isOperatingSystemAtLeastVersion:required] ? 1 : 0;
}
