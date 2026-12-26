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
@property(nonatomic) BOOL isPadding;   // filler between the files of a v2 torrent; not a real file, but it has an index
@end

@interface LTTrackerInfo : NSObject
@property(nonatomic, copy) NSString *url;
@property(nonatomic) int tier;
@property(nonatomic) int statusCode;   // 0 not contacted, 1 working, 2 updating, 3 not working
@property(nonatomic) int seeds;        // from the tracker's scrape; -1 = not reported
@property(nonatomic) int leeches;
@property(nonatomic) int timesDownloaded;
@property(nonatomic, copy) NSString *message;
@end

/// The expensive extras for the one torrent on screen: web seeds and the piece map.
@interface LTTorrentDetail : NSObject
@property(nonatomic, strong) NSArray<NSString *> *webSeeds;
/// One byte per piece: 0 = missing, 1 = have, 2 = downloading. Empty without metadata.
@property(nonatomic, copy) NSData *pieceStates;
/// One byte per piece: how many connected peers have it (capped at 255). Empty when seeding.
@property(nonatomic, copy) NSData *pieceAvailability;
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

/// What a session event is about, so the app can act on it. All of them end up in the log.
typedef NS_ENUM(NSInteger, LTEventKind) {
    LTEventLog, LTEventAdded, LTEventAddFailed, LTEventMetadata, LTEventChecked, LTEventFinished, LTEventMoved, LTEventError, LTEventFilesLeft, LTEventPeerBlocked, LTEventExternalAddress, LTEventMoveFailed
};
typedef NS_ENUM(NSInteger, LTLogLevel) { LTLogNormal, LTLogInfo, LTLogWarning, LTLogCritical };

/// What happens to the downloaded files of a torrent that is removed.
typedef NS_ENUM(NSInteger, LTRemovedFiles) { LTRemovedFilesKeep, LTRemovedFilesTrash, LTRemovedFilesErase };

@interface LTEvent : NSObject
@property(nonatomic) LTEventKind kind;
@property(nonatomic) LTLogLevel level;
@property(nonatomic, copy, nullable) NSString *infoHash;
@property(nonatomic, copy) NSString *message;   // the torrent's name for the kinds about one torrent
@property(nonatomic, strong) NSDate *date;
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
@property(nonatomic, strong, nullable) NSArray<LTFileInfo *> *files;        // nil unless asked for
@property(nonatomic, strong, nullable) NSArray<LTTrackerInfo *> *trackers;  // nil in the polls between
@property(nonatomic, copy) NSString *contentName;   // the one file or folder in savePath; "" when there are several
@property(nonatomic) int fileCount;
@property(nonatomic) BOOL hasMetadata;
@property(nonatomic) BOOL isPrivate;
@property(nonatomic) BOOL superSeeding;
@property(nonatomic) BOOL forced;                   // running outside the queue
@property(nonatomic) BOOL dhtDisabled;
@property(nonatomic) BOOL pexDisabled;
@property(nonatomic) BOOL lsdDisabled;
@property(nonatomic) int64_t sizeWanted;            // without the files that aren't downloaded
@property(nonatomic) int64_t sessionDownloaded;
@property(nonatomic) int64_t sessionUploaded;
@property(nonatomic) int64_t activeTime;            // seconds
@property(nonatomic) int64_t lastSeenComplete;      // unix seconds, 0 = never
@property(nonatomic) int64_t idleSeconds;           // since the last byte either way, -1 = never this session
@property(nonatomic) int64_t nextAnnounce;          // seconds
@property(nonatomic, copy) NSString *currentTracker;
@property(nonatomic, copy) NSString *errorText;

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
@property(nonatomic) BOOL listening;               // the incoming port is open on this Mac
@property(nonatomic) BOOL hasIncomingConnections;  // someone outside has reached it
@property(nonatomic) int64_t downloadRate;
@property(nonatomic) int64_t uploadRate;
@property(nonatomic) int64_t totalDownload;
@property(nonatomic) int64_t totalUpload;
@property(nonatomic, strong) NSArray<LTTorrentInfo *> *torrents;
@property(nonatomic, strong) NSArray<LTEvent *> *events;                       // since the last refresh
@property(nonatomic, strong) NSDictionary<NSString *, NSNumber *> *counters;   // libtorrent's session statistics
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
@property(nonatomic) int stopCondition;    // 0 = none, 1 = metadata received, 2 = files checked
@property(nonatomic) int maxConnections;   // 0 = unlimited
@property(nonatomic) int maxUploads;       // 0 = unlimited
@property(nonatomic) int downloadLimit;    // bytes/sec, 0 = unlimited
@property(nonatomic) int uploadLimit;
@property(nonatomic, strong, nullable) NSArray<NSString *> *extraTrackers;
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
@property(nonatomic) BOOL appendIncompleteSuffix;   // ".!qB" on files that aren't complete
/// Any other libtorrent setting, by libtorrent's name for it. Applied last, so it wins.
@property(nonatomic, strong, nullable) NSDictionary<NSString *, id> *settings;
@end

/// Result of parsing a magnet/.torrent source without adding it — used to detect duplicates
/// and to offer qBittorrent's "merge trackers from new source" prompt.
@interface LTSourceInfo : NSObject
@property(nonatomic) BOOL valid;
@property(nonatomic) BOOL isPrivate;
@property(nonatomic) BOOL hasMetadata;          // NO for a magnet whose metadata isn't fetched
@property(nonatomic, copy) NSString *infoHash;  // v1 hash if present, else v2; used for duplicate detection
@property(nonatomic, copy) NSString *infoHashV1;
@property(nonatomic, copy) NSString *infoHashV2;
@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) NSString *comment;
@property(nonatomic) int64_t totalSize;
@property(nonatomic) int64_t creationDate;      // unix seconds, 0 = none
@property(nonatomic, strong) NSArray<NSString *> *trackers;
@property(nonatomic, strong) NSArray<LTFileInfo *> *files;
@end

/// One torrent as the original qBittorrent saved it: a .fastresume file, which is libtorrent
/// resume data plus qBittorrent's own "qBt-" keys, and usually a .torrent file next to it.
@interface LTQBittorrentEntry : NSObject
@property(nonatomic, copy) NSString *infoHash;
@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) NSString *customName;       // "" unless renamed in qBittorrent
@property(nonatomic) BOOL hasMetadata;
@property(nonatomic) int64_t size;
@property(nonatomic) double progress;
@property(nonatomic) BOOL stopped;
@property(nonatomic, copy) NSString *currentPath;      // where the files are now
@property(nonatomic, copy) NSString *finalPath;        // where they go once complete
@property(nonatomic, copy) NSString *category;
@property(nonatomic, strong) NSArray<NSString *> *tags;
@property(nonatomic) BOOL firstLastPiecePriority;
@property(nonatomic) int ratioLimitThousandths;        // -2000 = follow global, -1000 = none
@property(nonatomic) int seedingTimeLimitMinutes;      // -2 = follow global, -1 = none
@end

/// Objective-C facade over a libtorrent session. Exposes only Foundation types so Swift
/// imports it through the bridging header; all C++/libtorrent/Boost stays in the .mm.
@interface LTEngineBridge : NSObject

+ (NSString *)libtorrentVersion;
/// libtorrent's own default, by its name for the setting. nil when there is no such setting.
+ (nullable id)defaultValueForSetting:(NSString *)name;

/// Creates the session and reloads any saved torrents from the resume directory.
/// Peer exchange is a session plugin, so it can only be chosen here.
/// dataFolder: where the torrents are remembered between launches.
- (instancetype)initWithDefaultSavePath:(NSString *)savePath dataFolder:(NSString *)dataFolder enablePeX:(BOOL)enablePeX;

/// Drain alerts (persisting resume data as it arrives) and return the whole session state.
/// Safe to call from a background queue while the other methods run on the main thread;
/// don't run two refreshes concurrently.
/// A torrent's file list is costly, so only the ones named are filled in; trackers and speed
/// limits come along when asked for.
- (LTSessionSnapshot *)refreshWithFilesFor:(NSSet<NSString *> *)infoHashes trackers:(BOOL)trackers;

// Adding
- (void)addMagnet:(NSString *)uri options:(LTAddOptions *)options;
- (void)addTorrentFile:(NSString *)path options:(LTAddOptions *)options;

// Importing from qBittorrent. Reading needs no session and never writes to the files.
+ (nullable LTQBittorrentEntry *)readQBittorrentResume:(NSString *)resumePath metadata:(nullable NSString *)torrentPath;
/// Returns the info-hash that the torrent goes by here, nil when it isn't added.
- (nullable NSString *)importQBittorrentResume:(NSString *)resumePath metadata:(nullable NSString *)torrentPath stopped:(BOOL)stopped;

// Duplicate handling: inspect a source without adding, then merge its trackers in.
- (LTSourceInfo *)parseSource:(NSString *)source isFile:(BOOL)isFile;
- (void)addTrackers:(NSString *)infoHash urls:(NSArray<NSString *> *)urls;
- (void)removeTrackers:(NSString *)infoHash urls:(NSArray<NSString *> *)urls;

// Connected peers for one torrent — fetched on demand for the selected torrent only.
/// What libtorrent has to tell, without the state of every torrent. Not on the main thread.
- (void)readAlerts;
- (NSArray<LTPeerInfo *> *)peersFor:(NSString *)infoHash;
- (LTTorrentDetail *)detailFor:(NSString *)infoHash;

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
- (void)remove:(NSString *)infoHash files:(LTRemovedFiles)files;
/// Waits (briefly) until the files of removed torrents are in the Trash.
- (void)finishRemovals;

// Storage / content
- (void)setLocation:(NSString *)infoHash path:(NSString *)path;
- (void)setSequential:(NSString *)infoHash enabled:(BOOL)enabled;
- (void)setFilePriority:(NSString *)infoHash fileIndex:(int)index priority:(int)priority;
- (void)renameFile:(NSString *)infoHash fileIndex:(int)index toPath:(NSString *)newPath;

// Per-torrent limits (bytes/sec, 0 = unlimited)
- (void)setDownloadLimit:(NSString *)infoHash bytesPerSecond:(int)limit;
- (void)setUploadLimit:(NSString *)infoHash bytesPerSecond:(int)limit;

- (void)setSessionPaused:(BOOL)paused;
- (void)setMaxConnections:(int)connections maxUploads:(int)uploads;   // for every torrent; 0 = unlimited

// Per-torrent switches
- (void)setSuperSeeding:(NSString *)infoHash enabled:(BOOL)enabled;
- (void)setDiscovery:(NSString *)infoHash dht:(BOOL)dht pex:(BOOL)pex lsd:(BOOL)lsd;

// Trackers, web seeds and peers
- (void)setTrackers:(NSString *)infoHash urls:(NSArray<NSString *> *)urls tiers:(NSArray<NSNumber *> *)tiers;
- (void)reannounce:(NSString *)infoHash trackers:(NSArray<NSString *> *)urls;
- (void)addWebSeeds:(NSString *)infoHash urls:(NSArray<NSString *> *)urls;
- (void)removeWebSeeds:(NSString *)infoHash urls:(NSArray<NSString *> *)urls;
/// "address:port", with IPv6 addresses in brackets. Returns how many could be read.
- (NSInteger)addPeers:(NSString *)infoHash addresses:(NSArray<NSString *> *)addresses;

/// The torrent's .torrent file, or nil while its metadata is unknown.
- (nullable NSData *)torrentData:(NSString *)infoHash;
- (NSArray<LTFileInfo *> *)filesFor:(NSString *)infoHash;

/// Fetches a magnet's file list without adding it. metadataFileFor: returns the .torrent file
/// once it is there.
- (void)startMetadataFetch:(NSString *)magnet;
- (nullable NSString *)metadataFileFor:(NSString *)infoHash;
- (void)cancelMetadataFetch:(NSString *)infoHash;

/// Blocks the addresses in a .dat, .p2p or .p2b list, and the ones banned by hand. Returns the
/// number of ranges in the list, or -1 when it can't be read. Slow with a long list.
- (NSInteger)applyIPFilter:(nullable NSString *)path banned:(NSArray<NSString *> *)addresses;

// Session-wide settings
- (void)applySettings:(LTSessionConfig *)config;

// Misc
- (nullable NSString *)magnetLinkFor:(NSString *)infoHash;
/// Asks every modified torrent to save resume data. Asynchronous: the files are written
/// when a later refresh (or flushResumeData) drains the resulting alerts.
- (void)saveAllResumeData;
/// Saves all resume data and blocks (a few seconds at most) until it is on disk. For quit.
- (void)flushResumeData;

@end

NS_ASSUME_NONNULL_END
