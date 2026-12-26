#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// What qBittorrent's "Create Torrent" window asks for.
@interface LTCreateOptions : NSObject
@property(nonatomic, copy) NSString *sourcePath;          // a file or a folder
@property(nonatomic) int format;                          // 0 = v1, 1 = hybrid, 2 = v2
@property(nonatomic) int pieceSize;                       // bytes, 0 = automatic
@property(nonatomic) BOOL isPrivate;
@property(nonatomic, strong) NSArray<NSArray<NSString *> *> *trackerTiers;
@property(nonatomic, strong) NSArray<NSString *> *webSeeds;
@property(nonatomic, copy) NSString *comment;
@property(nonatomic, copy) NSString *source;
@end

@interface LTTorrentCreator : NSObject
/// Reads and hashes everything, so call it off the main thread. The block gets 0…1 and
/// returns NO to stop.
+ (nullable NSData *)createWithOptions:(LTCreateOptions *)options
                              progress:(BOOL (^)(double))progress
                                 error:(NSError **)error;
/// How many pieces automatic or a chosen size gives.
+ (NSInteger)pieceCountFor:(NSString *)path pieceSize:(int)pieceSize format:(int)format;
@end

NS_ASSUME_NONNULL_END
