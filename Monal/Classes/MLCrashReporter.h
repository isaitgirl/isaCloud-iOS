//
//  MLCrashReporter.h
//  Monal
//
//  Created by admin on 21.06.23.
//  Copyright © 2023 monal-im.org. All rights reserved.
//

#ifndef MLCrashReporter_h
#define MLCrashReporter_h

@class UIViewController;

NS_ASSUME_NONNULL_BEGIN

@interface MLCrashReporter : NSObject
+(void) reportPendingCrashes;
//isaCloud: one archive of the logs (debug screen) to reports@, encrypted; completion on the main queue
+(void) sendLogArchive:(NSURL*) file completion:(void (^)(BOOL sent, NSString* _Nullable reason)) completion;
@end

NS_ASSUME_NONNULL_END

#endif /* MLCrashReporter_h */
