//
//  MLSQLite.h
//  Monal
//
//  Created by Thilo Molitor on 31.07.20.
//  Copyright © 2020 Monal.im. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <monalxmpp/MLConstants.h>

NS_ASSUME_NONNULL_BEGIN

typedef id _Nullable (^monal_sqlite_operations_t)(void);
typedef BOOL (^monal_sqlite_bool_operations_t)(void);

@interface MLSQLite : NSObject

+(id) sharedInstanceForFile:(NSString*) dbFile;

/// isaCloud: lock waits since the last call (used by the metrics sampler): number of retries and the longest wait in ms.
/// Consuming resets the counters, so every sample reports only what happened since the previous one.
+(NSDictionary*) consumeLockStatistics;

-(void) addEndTransactionTrigger:(monal_void_block_t) trigger withLocation:(NSString*) location;

-(void) voidReadTransaction:(monal_void_block_t) operations;
-(BOOL) boolReadTransaction:(monal_sqlite_bool_operations_t) operations;
-(id) idReadTransaction:(monal_sqlite_operations_t) operations;

-(void) voidWriteTransaction:(monal_void_block_t) operations;
-(BOOL) boolWriteTransaction:(monal_sqlite_bool_operations_t) operations;
-(id) idWriteTransaction:(monal_sqlite_operations_t) operations;

/// isaCloud C46/C41: called by prepareForFreeze after the accounts are frozen. Cancels the WAL checkpoint and waits (1.0 s at most)
/// for the running one, then waits (1 s per database at most) for writes in progress in other threads.
+(void) isaCloudQuiesceForFreeze;

-(id _Nullable) executeScalar:(NSString*) query;
-(id _Nullable) executeScalar:(NSString*) query andArguments:(NSArray*) args;

-(NSArray* _Nullable) executeScalarReader:(NSString*) query;
-(NSArray* _Nullable) executeScalarReader:(NSString*) query andArguments:(NSArray*) args;

-(NSMutableArray* _Nullable) executeReader:(NSString*) query;
-(NSMutableArray* _Nullable) executeReader:(NSString*) query andArguments:(NSArray*) args;

-(BOOL) executeNonQuery:(NSString*) query;
-(BOOL) executeNonQuery:(NSString*) query andArguments:(NSArray *) args;

-(NSNumber*) lastInsertId;

-(void) checkpointWal;
-(void) enableWAL;
-(BOOL) vacuum;
-(BOOL) vacuumInto:(NSString*) newFile;


@end

NS_ASSUME_NONNULL_END
