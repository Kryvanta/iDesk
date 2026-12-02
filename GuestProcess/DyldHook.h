#import <Foundation/Foundation.h>

/// Replaces one of dyld's API functions (dlopen, dlsym, etc.) for the whole process, by swapping its entry in dyld's
/// table of API functions. Writes the original function to `original`. NO if the table was not found.
BOOL GuestHookDyldAPI(const char *name, uint32_t skip, void **original, void *replacement);
