#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One file inside a torrent. `path` is the full path within the torrent; the display
/// name is derived from it on the Swift side.
@interface LTFileInfo : NSObject
@property(nonatomic, copy) NSString *path;
@property(nonatomic) int64_t size;
@property(nonatomic) double progress;
@property(nonatomic) int priority;   // libtorrent download_priority: 0 = skip, 4 = normal, 7 = top
@property(nonatomic) double availability;
@end

@interface LTTrackerInfo : NSObject
@property(nonatomic, copy) NSString *url;
@property(nonatomic) int tier;
@property(nonatomic) BOOL working;
@end

/// One connected peer, fetched on demand for the selected torrent (Peers tab).
@interface LTPeerInfo : NSObject
@property(nonatomic, copy) NSString *ip;
@property(nonatomic) int port;
@property(nonatomic, copy) NSString *client;
@property(nonatomic, copy) NSString *flags;       // qBittorrent-style letters, e.g. "D X H E"
@property(nonatomic, copy) NSString *connection;  // BT / µTP / Web
@property(nonatomic) double progress;
@property(nonatomic) int64_t downSpeed;
@property(nonatomic) int64_t upSpeed;
@property(nonatomic) int64_t downloaded;
@property(nonatomic) int64_t uploaded;
@end

@interface LTTorrentInfo : NSObject
@property(nonatomic, copy) NSString *infoHash;   // stable identity (hex)
@property(nonatomic, copy) NSString *name;
@property(nonatomic) int64_t size;
@property(nonatomic) double progress;
@property(nonatomic) int stateCode;              // see LTEngineBridge.mm
@property(nonatomic) BOOL sequential;
@property(nonatomic) int64_t downloadRate;
@property(nonatomic) int64_t uploadRate;
@property(nonatomic) int numSeeds;
@property(nonatomic) int numSeedsTotal;
@property(nonatomic) int numPeers;
@property(nonatomic) int numPeersTotal;
@property(nonatomic) int64_t downloaded;
@property(nonatomic) int64_t uploaded;
@property(nonatomic) double ratio;
@property(nonatomic) int64_t seedingTime;        // seconds spent seeding
@property(nonatomic) double availability;
@property(nonatomic) int etaSeconds;             // -1 when unknown
@property(nonatomic) int queuePosition;          // 0-based queue slot, -1 when not queued
@property(nonatomic, copy) NSString *savePath;
@property(nonatomic, strong) NSArray<LTFileInfo *> *files;
@property(nonatomic, strong) NSArray<LTTrackerInfo *> *trackers;

// Metadata for the General tab (cheap to compute, so populated for every torrent).
@property(nonatomic, copy) NSString *infoHashV1;
@property(nonatomic, copy) NSString *infoHashV2;
@property(nonatomic, copy) NSString *comment;
@property(nonatomic, copy) NSString *createdBy;
@property(nonatomic) int64_t creationDate;       // unix seconds, 0 = none
@property(nonatomic) int numPieces;
@property(nonatomic) int64_t pieceLength;
@property(nonatomic) int piecesHave;
@property(nonatomic) int64_t wasted;             // failed + redundant bytes
@property(nonatomic) int64_t addedTime;          // unix seconds
@property(nonatomic) int64_t completedTime;      // unix seconds, 0 = not complete
@property(nonatomic) int connectionsCurrent;
@property(nonatomic) int connectionsLimit;
@property(nonatomic) int64_t downloadLimit;      // bytes/sec, 0 = unlimited
@property(nonatomic) int64_t uploadLimit;        // bytes/sec, 0 = unlimited
@end

@interface LTSessionSnapshot : NSObject
@property(nonatomic) NSInteger dhtNodes;
@property(nonatomic) int64_t downloadRate;
@property(nonatomic) int64_t uploadRate;
@property(nonatomic) int64_t totalDownload;
@property(nonatomic) int64_t totalUpload;
@property(nonatomic, strong) NSArray<LTTorrentInfo *> *torrents;
@end

/// Options for adding a torrent, mirroring qBittorrent's "Add" dialog.
@interface LTAddOptions : NSObject
@property(nonatomic, copy, nullable) NSString *savePath;   // nil = engine default
@property(nonatomic) BOOL startStopped;
@property(nonatomic) BOOL sequential;
@property(nonatomic) BOOL skipHashCheck;
@property(nonatomic) BOOL preallocate;     // allocate full files up front vs. sparse
@property(nonatomic, strong, nullable) NSArray<NSNumber *> *filePriorities;  // per file: 0 skip, 4 normal
@property(nonatomic) int contentLayout;    // 0 = Original, 1 = create subfolder, 2 = no subfolder
@end

/// Session-wide tunables that map to libtorrent's settings_pack. Applied live via
/// -applySettings:, so changes in Preferences take effect without a restart.
@interface LTSessionConfig : NSObject
@property(nonatomic) int listenPort;
@property(nonatomic) BOOL portForwarding;   // UPnP + NAT-PMP
@property(nonatomic) int downloadLimit;     // bytes/sec, 0 = unlimited
@property(nonatomic) int uploadLimit;       // bytes/sec, 0 = unlimited
@property(nonatomic) int maxConnections;    // global connection limit
@property(nonatomic) int maxUploads;        // global upload (unchoke) slots
@property(nonatomic) BOOL rateLimitOverhead; // count estimated TCP/IP overhead against the limits
@property(nonatomic) BOOL rateLimitUTP;      // apply the rate limit to µTP peers as well as TCP
@property(nonatomic) BOOL rateLimitLAN;      // apply the rate limit to peers on the local network
@property(nonatomic) BOOL enableDHT;
@property(nonatomic) BOOL enableLSD;
@property(nonatomic) int encryptionMode;    // 0 = prefer, 1 = require, 2 = disable
@property(nonatomic) BOOL anonymousMode;
@property(nonatomic) BOOL queueingEnabled;  // honor the active-torrent limits below
@property(nonatomic) int maxActiveDownloads;
@property(nonatomic) int maxActiveUploads;   // active seeds
@property(nonatomic) int maxActiveTotal;
@end

/// Result of parsing a magnet/.torrent source without adding it — used to detect duplicates
/// and to offer qBittorrent's "merge trackers from new source" prompt.
@interface LTSourceInfo : NSObject
@property(nonatomic) BOOL valid;
@property(nonatomic) BOOL hasMetadata;          // NO for a magnet whose metadata isn't fetched
@property(nonatomic, copy) NSString *infoHash;  // best hash, used for duplicate detection
@property(nonatomic, copy) NSString *infoHashV1;
@property(nonatomic, copy) NSString *infoHashV2;
@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) NSString *comment;
@property(nonatomic) int64_t totalSize;
@property(nonatomic) int64_t creationDate;      // unix seconds, 0 = none
@property(nonatomic, strong) NSArray<NSString *> *trackers;
@property(nonatomic, strong) NSArray<LTFileInfo *> *files;
@end

/// Objective-C facade over a libtorrent session. Exposes only Foundation types so Swift
/// imports it through the bridging header; all C++/libtorrent/Boost stays in the .mm.
@interface LTEngineBridge : NSObject

+ (NSString *)libtorrentVersion;

/// Creates the session and reloads any saved torrents from the resume directory.
- (instancetype)initWithDefaultSavePath:(NSString *)savePath;

/// Drain alerts (persisting resume data as it arrives) and return the whole session state.
- (LTSessionSnapshot *)refresh;

// Adding
- (void)addMagnet:(NSString *)uri options:(LTAddOptions *)options;
- (void)addTorrentFile:(NSString *)path options:(LTAddOptions *)options;

// Duplicate handling: inspect a source without adding, then merge its trackers in.
- (LTSourceInfo *)parseSource:(NSString *)source isFile:(BOOL)isFile;
- (void)addTrackers:(NSString *)infoHash urls:(NSArray<NSString *> *)urls;

// Connected peers for one torrent — fetched on demand for the selected torrent only.
- (NSArray<LTPeerInfo *> *)peersFor:(NSString *)infoHash;

// Write the torrent's metadata back out to a .torrent file.
- (BOOL)exportTorrent:(NSString *)infoHash toPath:(NSString *)path;

// Raise (or reset) the priority of each file's first and last piece.
- (void)setFirstLastPiecePriority:(NSString *)infoHash enabled:(BOOL)enabled;

// Lifecycle
- (void)pause:(NSString *)infoHash;
- (void)resume:(NSString *)infoHash;
- (void)forceStart:(NSString *)infoHash;

// Queue reordering (auto-managed torrents)
- (void)queueTop:(NSString *)infoHash;
- (void)queueUp:(NSString *)infoHash;
- (void)queueDown:(NSString *)infoHash;
- (void)queueBottom:(NSString *)infoHash;
- (void)forceRecheck:(NSString *)infoHash;
- (void)forceReannounce:(NSString *)infoHash;
- (void)remove:(NSString *)infoHash deleteFiles:(BOOL)deleteFiles;

// Storage / content
- (void)setLocation:(NSString *)infoHash path:(NSString *)path;
- (void)setSequential:(NSString *)infoHash enabled:(BOOL)enabled;
- (void)setFilePriority:(NSString *)infoHash fileIndex:(int)index priority:(int)priority;
- (void)renameFile:(NSString *)infoHash fileIndex:(int)index toPath:(NSString *)newPath;

// Per-torrent limits (bytes/sec, 0 = unlimited)
- (void)setDownloadLimit:(NSString *)infoHash bytesPerSecond:(int)limit;
- (void)setUploadLimit:(NSString *)infoHash bytesPerSecond:(int)limit;

// Session-wide settings
- (void)applySettings:(LTSessionConfig *)config;

// Misc
- (nullable NSString *)magnetLinkFor:(NSString *)infoHash;
- (void)saveAllResumeData;

@end

NS_ASSUME_NONNULL_END
