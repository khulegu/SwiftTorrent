#import "LTEngineBridge+Private.h"

// session::status() and the *_notification masks are deprecated in 2.0 but remain the
// simplest source of global stats / a working alert mask.
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

@implementation LTFileInfo @end
@implementation LTTrackerInfo @end
@implementation LTTorrentDetail @end
@implementation LTTorrentInfo @end
@implementation LTPeerInfo @end
@implementation LTSessionSnapshot @end
@implementation LTAddOptions @end
@implementation LTSessionConfig @end
@implementation LTSourceInfo @end
@implementation LTQBittorrentEntry @end
@implementation LTEvent @end

// qBittorrent's suffix for files that aren't complete yet ("append .!qB extension").
extern std::string const kIncompleteSuffix = ".!qB";

namespace {

// The key a torrent is known by everywhere above the bridge (and its .fastresume name).
// The v1 hash is preferred over get_best(): a hybrid torrent added from a v1 magnet only
// reveals its v2 hash once metadata arrives, and get_best() would then switch to it —
// orphaning the category/tags/layout keyed by the hash the torrent was added under.
NSString *hashString(lt::info_hash_t const &ih) {
    std::ostringstream oss;
    if (ih.has_v1()) oss << ih.v1;
    else oss << ih.get_best();
    return [NSString stringWithUTF8String:oss.str().c_str()];
}

// The key the same torrent had before hashString preferred v1 (differs for hybrids only).
NSString *legacyHashString(lt::info_hash_t const &ih) {
    std::ostringstream oss;
    oss << ih.get_best();
    return [NSString stringWithUTF8String:oss.str().c_str()];
}

// Never nil: tracker URLs, comments and peer client names are arbitrary bytes off the
// wire, and a nil here would throw from -addObject: or land in a nonnull property.
// Invalid UTF-8 falls back to Latin-1, which accepts any byte sequence.
NSString *str(std::string const &s) {
    NSString *r = [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSUTF8StringEncoding];
    if (!r) r = [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSISOLatin1StringEncoding];
    return r ?: @"";
}

// Call from a catch (...) block. libtorrent throws (e.g. invalid_torrent_handle when a
// torrent goes away between a validity check and the call); an exception that unwinds
// out of the bridge into Swift terminates the app, so every entry point swallows + logs.
void logBridgeException(SEL sel) {
    try { throw; }
    catch (std::exception const &e) { NSLog(@"[LTEngineBridge] %@ failed: %s", NSStringFromSelector(sel), e.what()); }
    catch (...) { NSLog(@"[LTEngineBridge] %@ failed", NSStringFromSelector(sel)); }
}

// Average swarm availability across a file's pieces, plus our own copy (qBittorrent-style:
// a fully-downloaded file is at least 1.0). Returns 0 when piece availability is unknown.
double fileAvailability(lt::file_storage const &fs, lt::file_index_t i,
                        std::vector<int> const &pieceAvail, double progress) {
    double own = progress >= 1.0 ? 1.0 : progress;
    if (pieceAvail.empty() || fs.file_size(i) == 0) return own;
    int first = static_cast<int>(fs.map_file(i, 0, 0).piece);
    int last = static_cast<int>(fs.map_file(i, fs.file_size(i) - 1, 0).piece);
    long sum = 0;
    int n = 0;
    for (int p = first; p <= last && p < (int)pieceAvail.size(); ++p) {
        if (p < 0) continue;
        sum += pieceAvail[p];
        ++n;
    }
    double swarm = n > 0 ? (double)sum / n : 0.0;
    return swarm + own;
}

// qBittorrent-style flag letters describing a peer's interest/choke/source/encryption state.
NSString *peerFlags(lt::peer_info const &p) {
    using pi = lt::peer_info;
    std::string s;
    auto add = [&](char const *code) { if (!s.empty()) s += " "; s += code; };

    if (p.flags & pi::interesting) add((p.flags & pi::remote_choked) ? "d" : "D");
    if (p.flags & pi::remote_interested) add((p.flags & pi::choked) ? "u" : "U");
    if (!(p.flags & pi::interesting) && !(p.flags & pi::remote_choked)) add("K");
    if (!(p.flags & pi::remote_interested) && !(p.flags & pi::choked)) add("?");
    if (p.flags & pi::optimistic_unchoke) add("O");
    if (p.flags & pi::snubbed) add("S");
    if (!(p.flags & pi::outgoing_connection)) add("I");
    if (p.source & pi::dht) add("H");
    if (p.source & pi::pex) add("X");
    if (p.source & pi::lsd) add("L");
    if (p.flags & pi::rc4_encrypted) add("E");
    else if (p.flags & pi::plaintext_encrypted) add("e");
    if (p.flags & pi::utp_socket) add("P");
    return str(s);
}

NSString *peerConnection(lt::peer_info const &p) {
    using pi = lt::peer_info;
    if (p.connection_type == pi::web_seed || p.connection_type == pi::http_seed) return @"Web";
    if (p.flags & pi::utp_socket) return @"µTP";
    return @"BT";
}

/// Moves a torrent's files to the Trash. Its folder goes as one item, unless there is something
/// else in it: then only the torrent's own files go. Files that aren't there are no error.
NSError *moveToTrash(NSArray<NSString *> *paths, NSString *folder) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *incomplete = str(kIncompleteSuffix);
    NSString *(^plain)(NSString *) = ^(NSString *path) {
        // Compared by letters, not by bytes: a disk may store "é" in another way. And without
        // the suffix, in case a file got its real name a moment ago.
        path = path.stringByStandardizingPath.precomposedStringWithCanonicalMapping;
        return [path hasSuffix:incomplete] ? [path substringToIndex:path.length - incomplete.length] : path;
    };
    NSArray<NSString *> *base = folder.stringByStandardizingPath.pathComponents;
    NSMutableSet<NSString *> *own = [NSMutableSet set];
    NSMutableOrderedSet<NSString *> *roots = [NSMutableOrderedSet orderedSet];
    for (NSString *path in paths) {
        [own addObject:plain(path)];
        NSArray<NSString *> *parts = path.stringByStandardizingPath.pathComponents;
        // Deeper than the save path: its first folder there. Elsewhere (renamed to an absolute path): only itself.
        BOOL const inside = parts.count > base.count + 1 && [[parts subarrayWithRange:NSMakeRange(0, base.count)] isEqualToArray:base];
        [roots addObject:inside ? [NSString pathWithComponents:[parts subarrayWithRange:NSMakeRange(0, base.count + 1)]] : path];
    }

    NSError *problem = nil;
    NSError *__strong *problemOut = &problem;
    void (^trash)(NSString *) = ^(NSString *path) {
        NSError *error = nil;
        if ([files fileExistsAtPath:path] && ![files trashItemAtURL:[NSURL fileURLWithPath:path] resultingItemURL:nil error:&error] && !*problemOut) *problemOut = error;
    };
    for (NSString *root in roots) {
        BOOL isFolder = NO;
        if (![files fileExistsAtPath:root isDirectory:&isFolder]) {
            trash([root stringByAppendingString:incomplete]);
            continue;
        }
        if (!isFolder) { trash(root); continue; }
        NSArray<NSString *> *contents = [files subpathsOfDirectoryAtPath:root error:nil];
        BOOL onlyOwn = contents != nil;   // a folder that can't be read may hold anything
        NSMutableArray<NSString *> *ownFiles = [NSMutableArray array], *folders = [NSMutableArray arrayWithObject:root];
        for (NSString *item in contents) {
            NSString *path = [root stringByAppendingPathComponent:item];
            NSString *type = [files attributesOfItemAtPath:path error:nil].fileType;
            if ([type isEqualToString:NSFileTypeDirectory]) [folders addObject:path];
            else if ([own containsObject:plain(path)]) [ownFiles addObject:path];
            else if (![item.lastPathComponent isEqualToString:@".DS_Store"]) onlyOwn = NO;
        }
        if (onlyOwn) { trash(root); continue; }
        for (NSString *path in ownFiles) trash(path);
        // rmdir only takes empty folders, the deepest first.
        for (NSString *path in [folders sortedArrayUsingComparator:^(NSString *a, NSString *b) { return [@(b.length) compare:@(a.length)]; }]) rmdir(path.fileSystemRepresentation);
    }
    return problem;
}

// A tracker is announced to once per listen interface and protocol version. Fold those into
// the single row qBittorrent shows: any success wins, then an announce in progress, and it
// only counts as failing when nothing got through.
void fillTrackerStatus(LTTrackerInfo *out, lt::announce_entry const &ae) {
    bool working = false, updating = false, failing = false;
    int seeds = -1, leeches = -1, downloaded = -1;
    std::string okMessage, failMessage;
    for (lt::announce_endpoint const &ep : ae.endpoints) {
        if (!ep.enabled) continue;
        for (lt::protocol_version v : {lt::protocol_version::V1, lt::protocol_version::V2}) {
            lt::announce_infohash const &ih = ep.info_hashes[v];
            seeds = std::max(seeds, ih.scrape_complete);
            leeches = std::max(leeches, ih.scrape_incomplete);
            downloaded = std::max(downloaded, ih.scrape_downloaded);
            if (ih.updating) updating = true;
            if (ih.fails > 0) {
                failing = true;
                if (failMessage.empty()) failMessage = !ih.message.empty() ? ih.message : ih.last_error.message();
            } else if (ae.verified && ih.start_sent) {
                working = true;
                if (okMessage.empty()) okMessage = ih.message;
            }
        }
    }
    out.statusCode = working ? 1 : updating ? 2 : failing ? 3 : 0;
    out.seeds = seeds;
    out.leeches = leeches;
    out.timesDownloaded = downloaded;
    out.message = str(working ? okMessage : failMessage);
}

int stateCodeFor(lt::torrent_status const &st) {
    if (st.errc) return 7;
    if (st.moving_storage) return 11;
    bool paused = bool(st.flags & lt::torrent_flags::paused);
    bool autoManaged = bool(st.flags & lt::torrent_flags::auto_managed);
    bool finished = (st.state == lt::torrent_status::seeding || st.is_finished);
    if (paused) {
        // An auto-managed torrent that is paused is queued by the session, not stopped by
        // the user; a paused torrent that is NOT auto-managed is a real user stop.
        if (autoManaged) return finished ? 10 : 9;  // queuedUpload : queuedDownload
        return finished ? 5 : 4;                     // pausedUpload : pausedDownload
    }
    switch (st.state) {
        case lt::torrent_status::checking_files:
        case lt::torrent_status::checking_resume_data: return 6;
        case lt::torrent_status::downloading_metadata: return 8;
        case lt::torrent_status::downloading: return st.download_payload_rate > 0 ? 0 : 1;
        case lt::torrent_status::finished:
        case lt::torrent_status::seeding: return st.upload_payload_rate > 0 ? 2 : 3;
        default: return 1;
    }
}

}  // namespace

namespace {
/// The common top-level directory shared by every file, or "" when there isn't one (a
/// single-file torrent, or files already at the torrent root). Drives content layout.
std::string rootFolder(std::vector<std::string> const &paths) {
    if (paths.empty()) return "";
    std::string const &first = paths.front();
    auto slash = first.find('/');
    if (slash == std::string::npos) return "";
    std::string root = first.substr(0, slash);
    for (std::string const &p : paths) {
        if (p.size() <= root.size() || p.compare(0, root.size(), root) != 0 || p[root.size()] != '/')
            return "";
    }
    return root;
}

/// Only for a torrent_info that no session has.
std::vector<std::string> filePaths(lt::file_storage const &fs) {
    std::vector<std::string> paths;
    paths.reserve(fs.num_files());
    for (lt::file_index_t i(0); i < fs.end_file(); ++i) paths.push_back(fs.file_path(i));
    return paths;
}
}  // namespace

namespace {
/// A file's name as people know it, without the suffix it carries while incomplete.
std::string displayPath(std::string const &path) {
    std::size_t const n = kIncompleteSuffix.size();
    if (path.size() > n && path.compare(path.size() - n, n, kIncompleteSuffix) == 0) return path.substr(0, path.size() - n);
    return path;
}

/// Where each file goes for a content layout: its path with the root folder added or removed.
std::string layoutPath(std::string const &path, std::string const &root, std::string const &name, int layout, int count) {
    if (layout == 2 && !root.empty()) return path.substr(root.size() + 1);
    // "Create subfolder" is a no-op for a single-file torrent (qBittorrent matches this),
    // otherwise it would nest the file inside a same-named folder (movie.mkv/movie.mkv).
    if (layout == 1 && root.empty() && count > 1) return name + "/" + path;
    return path;
}

/// The torrent in a pair of qBittorrent files, or false when they can't be read.
bool readQBittorrentParams(NSData *resume, NSString *torrentPath, lt::add_torrent_params &params) {
    if (resume.length == 0) return false;
    lt::error_code ec;
    params = lt::read_resume_data(lt::span<char const>(static_cast<char const *>(resume.bytes), (long)resume.length), ec);
    if (ec) return false;
    if (!params.ti && torrentPath.length > 0) {
        auto ti = std::make_shared<lt::torrent_info>(std::string(torrentPath.UTF8String), ec);
        // Only metadata that really belongs to this resume data may be used with it.
        lt::info_hash_t const &want = params.info_hashes;
        lt::info_hash_t const have = ti ? ti->info_hashes() : lt::info_hash_t();
        bool const unknown = !want.has_v1() && !want.has_v2();
        bool const matches = (want.has_v1() && want.v1 == have.v1) || (want.has_v2() && want.v2 == have.v2);
        if (!ec && (unknown || matches)) params.ti = ti;
    }
    if (params.ti) params.info_hashes = params.ti->info_hashes();
    return params.info_hashes.has_v1() || params.info_hashes.has_v2();
}
}  // namespace

NSString *LTString(std::string const &s) { return str(s); }
void LTLogException(SEL sel) { logBridgeException(sel); }

@implementation LTEngineBridge

+ (id)defaultValueForSetting:(NSString *)name {
    static lt::settings_pack const defaults = lt::default_settings();
    int const setting = lt::setting_by_name(name.UTF8String);
    if (setting < 0) return nil;
    switch (setting & lt::settings_pack::type_mask) {
        case lt::settings_pack::string_type_base: return str(defaults.get_str(setting));
        case lt::settings_pack::int_type_base: return @(defaults.get_int(setting));
        default: return @(defaults.get_bool(setting));
    }
}

+ (NSString *)libtorrentVersion {
    return [NSString stringWithUTF8String:lt::version()];
}

- (instancetype)initWithDefaultSavePath:(NSString *)savePath enablePeX:(BOOL)enablePeX {
    self = [super init];
    if (self) {
        _defaultSavePath = std::string(savePath.UTF8String);
        _events = [NSMutableArray array];
        [self prepareResumeDirectory];

        lt::settings_pack sp;
        sp.set_str(lt::settings_pack::listen_interfaces, "0.0.0.0:6881");
        NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0";
        sp.set_str(lt::settings_pack::user_agent, "qBittorrentSwift/" + std::string(version.UTF8String) + " libtorrent/" LIBTORRENT_VERSION);
        sp.set_bool(lt::settings_pack::enable_dht, true);
        sp.set_bool(lt::settings_pack::enable_lsd, true);
        sp.set_int(lt::settings_pack::alert_mask,
                   lt::alert::error_notification | lt::alert::storage_notification | lt::alert::status_notification
                       | lt::alert_category::file_progress | lt::alert_category::ip_block | lt::alert_category::port_mapping);
        // The DHT nodes of last time, so that finding peers doesn't start from nothing.
        lt::session_params params;
        if (NSData *state = [NSData dataWithContentsOfFile:str(_sessionStatePath)]) {
            try {
                params = lt::read_session_params(lt::span<char const>(static_cast<char const *>(state.bytes), (long)state.length),
                                                 lt::session_handle::save_dht_state);
            } catch (...) { logBridgeException(_cmd); }
        }
        params.settings = sp;   // default plugins: metadata, peer exchange, smart ban
        if (!enablePeX) params.extensions.clear();
        _session = std::make_unique<lt::session>(std::move(params));
        if (!enablePeX) {
            _session->add_extension(&lt::create_ut_metadata_plugin);
            _session->add_extension(&lt::create_smart_ban_plugin);
        }

        [self loadSavedTorrents];
    }
    return self;
}

- (void)prepareResumeDirectory {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = [paths.firstObject stringByAppendingPathComponent:@"qBittorrentSwift/resume"];
    [[NSFileManager defaultManager] createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:nil];
    _resumeDir = std::string(base.UTF8String);
    _sessionStatePath = std::string([base.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"session.state"].UTF8String);
}

- (void)loadSavedTorrents {
    try {
        NSString *dir = str(_resumeDir);
        NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
        std::vector<std::pair<std::string, lt::add_torrent_params>> saved;   // by the name of the file, which is the key
        std::set<std::string> underV1;   // the shortened v2 hashes of hybrid torrents that go by their v1 hash
        for (NSString *file in files) {
            if (![file.pathExtension isEqualToString:@"fastresume"]) continue;
            NSData *data = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:file]];
            if (!data) continue;
            lt::error_code ec;
            lt::add_torrent_params params =
                lt::read_resume_data(lt::span<char const>(static_cast<char const *>(data.bytes), (long)data.length), ec);
            if (ec) continue;
            if (!params.info_hashes.has_v1() && !params.info_hashes.has_v2() && params.ti) params.info_hashes = params.ti->info_hashes();
            NSString *name = file.stringByDeletingPathExtension;
            if (params.info_hashes.has_v1() && params.info_hashes.has_v2() && [name isEqualToString:hashString(params.info_hashes)]) {
                underV1.insert(std::string(legacyHashString(params.info_hashes).UTF8String));
            }
            saved.emplace_back(std::string(name.UTF8String), std::move(params));
        }
        for (auto &[name, params] : saved) {
            // Earlier versions left the file from before the file list came next to the one after it.
            if (underV1.count(name)) continue;
            std::string const legacy(legacyHashString(params.info_hashes).UTF8String);
            bool const isMagnet = !params.ti && name.size() == 40 && params.info_hashes.has_v1() != params.info_hashes.has_v2();
            if (isMagnet || (params.info_hashes.has_v2() && name == legacy)) {
                std::lock_guard<std::mutex> guard(_keyLock);
                _keys[name] = name;
                _keys[std::string(hashString(params.info_hashes).UTF8String)] = name;
            }
            _restored.insert(std::string([self keyOf:params.info_hashes].UTF8String));
            if (params.flags & lt::torrent_flags::upload_mode) {
                // Still waiting for its file list, to stop there. Or a full disk last time: try again.
                if (!params.ti) _stopOnMetadata.insert(std::string([self keyOf:params.info_hashes].UTF8String));
                else params.flags &= ~lt::torrent_flags::upload_mode;
            }
            _session->async_add_torrent(std::move(params));
        }
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (NSString *)keyOf:(lt::info_hash_t const &)hashes {
    NSString *own = hashString(hashes);
    std::lock_guard<std::mutex> guard(_keyLock);
    if (_keys.empty()) return own;
    if (auto const it = _keys.find(std::string(own.UTF8String)); it != _keys.end()) return str(it->second);
    if (!hashes.has_v1() || !hashes.has_v2()) return own;
    auto const it = _keys.find(std::string(legacyHashString(hashes).UTF8String));
    if (it == _keys.end()) return own;
    std::string const key = it->second;
    _keys[std::string(own.UTF8String)] = key;
    return str(key);
}

- (NSString *)keyOfNew:(lt::info_hash_t const &)hashes adding:(BOOL)adding {
    if (hashes.has_v1() == hashes.has_v2()) return [self keyOf:hashes];
    // Only the session knows whether this is one of the two hashes of a torrent that is there. As a v1
    // hash it can also be a shortened v2 one, which is what qBittorrent calls the torrent ID.
    lt::torrent_handle const known = _session ? _session->find_torrent(hashes.has_v1() ? hashes.v1 : hashes.get_best()) : lt::torrent_handle();
    if (known.is_valid()) return [self keyOf:known.info_hashes()];
    NSString *key = [self keyOf:hashes];
    if (adding) [self remember:key of:hashes];
    return key;
}

- (void)remember:(NSString *)key of:(lt::info_hash_t const &)hashes {
    std::lock_guard<std::mutex> guard(_keyLock);
    _keys.emplace(std::string(hashString(hashes).UTF8String), std::string(key.UTF8String));
}

/// For a torrent that goes away: added again by its other hash, it goes by that one.
- (void)forgetKeyOf:(lt::info_hash_t const &)hashes {
    if (!hashes.has_v1()) return;
    std::lock_guard<std::mutex> guard(_keyLock);
    auto const it = _keys.find(std::string(hashString(hashes).UTF8String));
    if (it != _keys.end() && it->second == it->first) _keys.erase(it);
}

- (lt::torrent_handle)handleFor:(NSString *)infoHash {
    std::lock_guard<std::mutex> guard(_stateLock);
    auto it = _handles.find(std::string(infoHash.UTF8String));
    return it != _handles.end() ? it->second : lt::torrent_handle();
}

// Every save request is answered by exactly one save_resume_data(_failed)_alert; counting
// them is what lets flushResumeData know when everything has reached disk.
- (void)requestSave:(lt::torrent_handle const &)h flags:(lt::resume_data_flags_t)flags {
    if (!h.is_valid()) return;
    ++_pendingSaves;
    try { h.save_resume_data(flags); }
    catch (...) { --_pendingSaves; }
}

- (void)writeResumeData:(lt::save_resume_data_alert const *)alert {
    // Name the file from the saved params, not the handle: the handle of a torrent removed
    // since the save was requested is dead and reports an all-zero hash.
    lt::info_hash_t ih = alert->params.info_hashes;
    if (!ih.has_v1() && !ih.has_v2() && alert->params.ti) ih = alert->params.ti->info_hashes();
    if (!ih.has_v1() && !ih.has_v2()) return;
    NSString *hash = [self keyOf:ih];
    {
        std::lock_guard<std::mutex> guard(_stateLock);
        if (_metadataFetches.count(std::string(hash.UTF8String))) return;
    }
    {
        // A save that was in flight when the torrent was removed must not put its
        // .fastresume back, or the torrent would reappear on the next launch.
        std::lock_guard<std::mutex> guard(_stateLock);
        if (_removed.count(std::string(hash.UTF8String))) return;
    }
    std::vector<char> buffer = lt::write_resume_data_buf(alert->params);
    NSString *path = [str(_resumeDir) stringByAppendingPathComponent:[hash stringByAppendingPathExtension:@"fastresume"]];
    [[NSData dataWithBytes:buffer.data() length:buffer.size()] writeToFile:path atomically:YES];
}

- (void)drainAlerts {
    if (!_session) return;
    [self handleAlerts];
    [self trashClosedFiles];
}

- (void)readAlerts {
    try { [self drainAlerts]; } catch (...) { logBridgeException(_cmd); }
}

- (void)handleAlerts {
    std::lock_guard<std::mutex> guard(_alertLock);
    std::vector<lt::alert *> alerts;
    _session->pop_alerts(&alerts);
    for (lt::alert *a : alerts) {
        try {
            if (auto *rd = lt::alert_cast<lt::save_resume_data_alert>(a)) {
                --_pendingSaves;
                [self writeResumeData:rd];
            } else if (lt::alert_cast<lt::save_resume_data_failed_alert>(a)) {
                --_pendingSaves;   // usually just "not modified since the last save"
            } else {
                [self handleAlert:a];
            }
        } catch (...) {
            logBridgeException(_cmd);
        }
    }
    // Once for all files that were changed, when libtorrent has taken over their priorities: that sets
    // every piece to the priority of its file.
    for (std::string const &key : _changedPriorities) {
        std::lock_guard<std::mutex> order(_priorityLock);
        bool boosted;
        {
            std::lock_guard<std::mutex> state(_stateLock);
            boosted = _firstLast.count(key) > 0;
        }
        if (boosted) [self applyFirstLast:str(key) enabled:YES];
    }
    _changedPriorities.clear();
}

- (void)note:(LTEventKind)kind level:(LTLogLevel)level hash:(NSString *)hash message:(NSString *)message {
    LTEvent *event = [LTEvent new];
    event.kind = kind;
    event.level = level;
    event.infoHash = hash;
    event.message = message;
    event.date = [NSDate date];
    std::lock_guard<std::mutex> guard(_stateLock);
    [_events addObject:event];
}

- (BOOL)isMetadataFetch:(NSString *)hash {
    std::lock_guard<std::mutex> guard(_stateLock);
    return _metadataFetches.count(std::string(hash.UTF8String)) > 0;
}

/// Everything the session reports, apart from resume data: keeps the files in order and passes
/// on what the app acts on or writes in its log.
- (void)handleAlert:(lt::alert *)a {
    if (auto *stats = lt::alert_cast<lt::session_stats_alert>(a)) {
        static std::map<std::string, int> const metrics = [] {
            std::map<std::string, int> found;
            for (char const *name : {"disk.queued_write_bytes", "disk.num_blocks_read", "disk.num_blocks_written", "disk.disk_job_time",
                                     "disk.queued_disk_jobs", "disk.num_read_ops", "disk.num_write_ops", "disk.disk_blocks_in_use",
                                     "peer.num_peers_connected", "peer.num_peers_up_disk", "peer.num_peers_down_disk",
                                     "net.recv_ip_overhead_bytes", "net.sent_ip_overhead_bytes", "net.recv_failed_bytes",
                                     "net.recv_redundant_bytes"}) {
                int const index = lt::find_metric_idx(name);
                if (index >= 0) found[name] = index;
            }
            return found;
        }();
        lt::span<std::int64_t const> values = stats->counters();
        std::lock_guard<std::mutex> guard(_stateLock);
        for (auto const &[name, index] : metrics) if (index < (int)values.size()) _counters[name] = values[index];
        return;
    }
    if (auto *blocked = lt::alert_cast<lt::peer_blocked_alert>(a)) {
        [self note:LTEventPeerBlocked level:LTLogInfo hash:nil message:str(blocked->endpoint.address().to_string())];
        return;
    }
    if (auto *ok = lt::alert_cast<lt::listen_succeeded_alert>(a)) {
        [self note:LTEventLog level:LTLogInfo hash:nil message:str(ok->message())];
        return;
    }
    if (auto *failed = lt::alert_cast<lt::listen_failed_alert>(a)) {
        [self note:LTEventLog level:LTLogCritical hash:nil message:str(failed->message())];
        return;
    }
    if (auto *ip = lt::alert_cast<lt::external_ip_alert>(a)) {
        [self note:LTEventExternalAddress level:LTLogInfo hash:nil message:str(ip->external_address.to_string())];
        return;
    }
    if (lt::alert_cast<lt::portmap_alert>(a)) {
        [self note:LTEventLog level:LTLogInfo hash:nil message:str(a->message())];
        return;
    }
    if (lt::alert_cast<lt::portmap_error_alert>(a) || lt::alert_cast<lt::performance_alert>(a)) {
        [self note:LTEventLog level:LTLogWarning hash:nil message:str(a->message())];
        return;
    }
    if (auto *gone = lt::alert_cast<lt::torrent_delete_failed_alert>(a)) {
        [self note:LTEventLog level:LTLogWarning hash:nil message:str(gone->message())];
        return;
    }

    if (auto *removed = lt::alert_cast<lt::torrent_removed_alert>(a)) {
        // Comes when the disk is done with the torrent: everything is written and closed.
        std::lock_guard<std::mutex> guard(_stateLock);
        for (LTLeavingFiles &files : _leaving) if (files.handle == removed->handle) files.closed = true;
        return;
    }

    if (auto *dropped = lt::alert_cast<lt::alerts_dropped_alert>(a)) {
        if (dropped->dropped_alerts[lt::file_renamed_alert::alert_type] || dropped->dropped_alerts[lt::file_rename_failed_alert::alert_type]) {
            std::lock_guard<std::mutex> guard(_stateLock);
            for (auto &entry : _fileNames) { entry.second.renames.clear(); ++entry.second.doubts; }
        }
        if (dropped->dropped_alerts[lt::file_prio_alert::alert_type]) {
            std::lock_guard<std::mutex> guard(_stateLock);
            _changedPriorities = _firstLast;
        }
        return;
    }

    auto *ta = dynamic_cast<lt::torrent_alert *>(a);
    if (!ta) return;
    if (auto *at = lt::alert_cast<lt::add_torrent_alert>(a); at && at->error) {
        if ([self isMetadataFetch:[self keyOf:at->params.info_hashes]]) return;
        [self note:LTEventAddFailed level:LTLogWarning hash:[self keyOf:at->params.info_hashes] message:str(at->message())];
        return;
    }
    if (!ta->handle.is_valid()) return;
    lt::torrent_handle const h = ta->handle;
    NSString *hash = [self keyOf:h.info_hashes()];
    std::string const key(hash.UTF8String);
    BOOL const fetching = [self isMetadataFetch:hash];
    NSString *name = str(ta->torrent_name());

    if (auto *md = lt::alert_cast<lt::metadata_received_alert>(a)) {
        if (fetching) { [self finishMetadataFetch:key handle:md->handle]; return; }
        // The file list of a magnet just arrived: do what had to wait for it, then save.
        int layout = 0;
        bool stop = false;
        {
            std::lock_guard<std::mutex> state(_stateLock);
            auto it = _pendingLayout.find(key);
            if (it != _pendingLayout.end()) { layout = it->second; _pendingLayout.erase(it); }
            stop = _stopOnMetadata.erase(key) > 0;
        }
        if (stop) { h.unset_flags(lt::torrent_flags::auto_managed); h.pause(); h.unset_flags(lt::torrent_flags::upload_mode); }
        [self applyLayout:layout toHandle:h];
        [self requestSave:h flags:lt::torrent_handle::save_info_dict];
        [self note:LTEventMetadata level:LTLogNormal hash:hash message:name];
        return;
    }
    if (fetching) return;

    if (lt::alert_cast<lt::add_torrent_alert>(a)) {
        // Persist a new torrent right away rather than at the next periodic save, so one
        // added moments before a quit or crash is still there on relaunch.
        [self requestSave:h flags:lt::torrent_handle::save_info_dict | lt::torrent_handle::only_if_modified];
        bool restored;
        {
            std::lock_guard<std::mutex> guard(_stateLock);
            restored = _restored.erase(key) > 0;
        }
        if (restored) [self note:LTEventLog level:LTLogNormal hash:nil message:[@"Restored: " stringByAppendingString:name]];
        else [self note:LTEventAdded level:LTLogNormal hash:hash message:name];
    } else if (auto *fc = lt::alert_cast<lt::file_completed_alert>(a)) {
        [self dropIncompleteSuffix:h file:fc->index];
    } else if (lt::alert_cast<lt::torrent_finished_alert>(a)) {
        [self dropIncompleteSuffixes:h];
        [self requestSave:h flags:lt::torrent_handle::save_info_dict];
        // Only a download that really ended now counts, not files that were already there.
        if (h.status({}).total_payload_download > 0) [self note:LTEventFinished level:LTLogNormal hash:hash message:name];
    } else if (lt::alert_cast<lt::torrent_checked_alert>(a)) {
        [self dropIncompleteSuffixes:h];
        [self note:LTEventChecked level:LTLogInfo hash:hash message:name];
    } else if (auto *moved = lt::alert_cast<lt::storage_moved_alert>(a)) {
        [self requestSave:h flags:lt::torrent_handle::save_info_dict];
        [self note:LTEventMoved level:LTLogNormal hash:hash
           message:[NSString stringWithFormat:@"%@ → %@", name, str(moved->storage_path())]];
    } else if (auto *renamed = lt::alert_cast<lt::file_renamed_alert>(a)) {
        std::string const now = renamed->new_name();
        bool const isLast = [self renameAnswered:h key:key file:static_cast<int>(renamed->index) name:&now];
        // A magnet can be complete before its files even got the suffix.
        if (isLast && displayPath(now) != now) {
            std::shared_ptr<const lt::torrent_info> ti = h.torrent_file();
            std::vector<std::int64_t> done;
            h.file_progress(done);
            auto const at = static_cast<std::size_t>(static_cast<int>(renamed->index));
            if (ti && at < done.size() && done[at] == ti->files().file_size(renamed->index)) [self dropIncompleteSuffix:h file:renamed->index];
        }
    } else if (lt::alert_cast<lt::file_prio_alert>(a)) {
        _changedPriorities.insert(key);
    } else if (lt::alert_cast<lt::storage_moved_failed_alert>(a)) {
        [self note:LTEventMoveFailed level:LTLogWarning hash:hash message:str(a->message())];
    } else if (lt::alert_cast<lt::fastresume_rejected_alert>(a) || lt::alert_cast<lt::file_rename_failed_alert>(a)) {
        if (auto *failed = lt::alert_cast<lt::file_rename_failed_alert>(a)) [self renameAnswered:h key:key file:static_cast<int>(failed->index) name:nullptr];
        [self note:LTEventLog level:LTLogWarning hash:hash message:str(a->message())];
    } else if (lt::alert_cast<lt::file_error_alert>(a) || lt::alert_cast<lt::torrent_error_alert>(a)) {
        [self note:LTEventError level:LTLogCritical hash:hash message:str(a->message())];
    }
}

/// Writes what was fetched for the Add dialog to a .torrent file and lets go of the torrent.
- (void)finishMetadataFetch:(std::string const &)key handle:(lt::torrent_handle const &)h {
    std::shared_ptr<const lt::torrent_info> ti = h.torrent_file();
    if (!ti) return;
    lt::add_torrent_params magnet;
    {
        std::lock_guard<std::mutex> guard(_stateLock);
        magnet = _metadataFetches[key];
    }
    auto const section = ti->info_section();
    std::vector<char> const info(section.begin(), section.end());
    std::string const path = [self writeFetched:key info:info magnet:magnet];
    [self cancelMetadataFetch:str(key)];
    std::lock_guard<std::mutex> guard(_stateLock);
    _fetchedMetadata[key] = {path, info};
}

/// The .torrent file of a magnet. By hand, because create_torrent refuses a v2 torrent whose piece hashes
/// aren't known yet, and a magnet's trackers aren't part of the metadata.
- (std::string)writeFetched:(std::string const &)key info:(std::vector<char> const &)info magnet:(lt::add_torrent_params const &)magnet {
    lt::entry e(lt::entry::dictionary_t);
    e["info"] = lt::entry::preformatted_type(info.begin(), info.end());
    std::map<int, lt::entry::list_type> tiers;
    for (std::size_t i = 0; i < magnet.trackers.size(); ++i) {
        tiers[i < magnet.tracker_tiers.size() ? magnet.tracker_tiers[i] : 0].emplace_back(magnet.trackers[i]);
    }
    if (!tiers.empty()) {
        e["announce"] = tiers.begin()->second.front().string();
        for (auto const &tier : tiers) e["announce-list"].list().emplace_back(tier.second);
    }
    for (std::string const &seed : magnet.url_seeds) e["url-list"].list().emplace_back(seed);
    std::vector<char> buffer;
    lt::bencode(std::back_inserter(buffer), e);
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"SwiftTorrent metadata"];
    [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path = [folder stringByAppendingPathComponent:[str(key) stringByAppendingPathExtension:@"torrent"]];
    [[NSData dataWithBytes:buffer.data() length:buffer.size()] writeToFile:path atomically:YES];
    return std::string(path.UTF8String);
}

// MARK: File names

- (std::shared_ptr<lt::torrent_info const>)copyOfInfo:(lt::torrent_handle const &)h {
    if (std::shared_ptr<lt::torrent_info const> ti = h.torrent_file_with_hashes()) return ti;
    if (!_session || !h.torrent_file()) return nullptr;
    // libtorrent gives no copy of a v2 torrent while hashes are missing, which is usual for a magnet
    // that is downloading. The predicate runs on libtorrent's thread as well, but goes through every torrent.
    std::shared_ptr<lt::torrent_info const> copy;
    _session->get_torrent_status([&](lt::torrent_status const &status) {
        if (status.handle == h) {
            if (auto const live = status.torrent_file.lock()) copy = std::make_shared<lt::torrent_info>(*live);
        }
        return false;
    }, lt::torrent_handle::query_torrent_file);
    return copy;
}

/// Makes sure that there is a copy of the names. NO without a file list.
- (BOOL)loadNames:(lt::torrent_handle const &)h key:(std::string const &)key {
    int doubts = 0, answers = 0;
    {
        std::lock_guard<std::mutex> guard(_stateLock);
        auto const it = _fileNames.find(key);
        if (it != _fileNames.end() && it->second.handle == h) {
            if (it->second.doubts == 0) return YES;
            doubts = it->second.doubts;
            answers = it->second.answers;
        }
    }
    std::shared_ptr<lt::torrent_info const> const ti = [self copyOfInfo:h];
    if (!ti) return NO;
    LTFileNames names;
    names.handle = h;
    names.paths = filePaths(ti->files());
    for (lt::file_index_t i(0); i < ti->files().end_file(); ++i) names.fileCount += !ti->files().pad_file_at(i);

    std::lock_guard<std::mutex> guard(_stateLock);
    auto const it = _fileNames.find(key);
    if (it != _fileNames.end() && it->second.handle == h) {
        if (it->second.doubts == 0) return YES;   // another thread was faster
        // What was asked for in the meantime still counts.
        for (auto const &[file, count] : it->second.renames) names.paths[file] = it->second.paths[file];
        names.renames = it->second.renames;
        names.answers = it->second.answers;
        // An answer that came during the copying may be missing in it.
        names.doubts = std::max(names.answers != answers ? 1 : 0, it->second.doubts - doubts);
    }
    _fileNames[key] = std::move(names);
    return YES;
}

- (std::vector<std::string>)namesOf:(lt::torrent_handle const &)h key:(std::string const &)key {
    if (![self loadNames:h key:key]) return {};
    std::lock_guard<std::mutex> guard(_stateLock);
    auto const it = _fileNames.find(key);
    return it != _fileNames.end() ? it->second.paths : std::vector<std::string>();
}

/// Every rename goes through here. The names have to be loaded.
/// - Parameter current: only when this is still its name.
- (void)rename:(lt::torrent_handle const &)h key:(std::string const &)key file:(int)index from:(std::string const &)current to:(std::string const &)path {
    {
        std::lock_guard<std::mutex> guard(_stateLock);
        auto const it = _fileNames.find(key);
        if (it == _fileNames.end() || it->second.handle != h || index < 0 || index >= (int)it->second.paths.size()) return;
        if (it->second.paths[index] != current) return;
        it->second.paths[index] = path;
        it->second.isContentNameKnown = false;
        ++it->second.renames[index];
    }
    h.rename_file(lt::file_index_t(index), path);
}

/// - Parameter name: nil when it failed.
/// - Returns: whether no newer rename of the file is on its way.
- (BOOL)renameAnswered:(lt::torrent_handle const &)h key:(std::string const &)key file:(int)index name:(std::string const *)name {
    std::lock_guard<std::mutex> guard(_stateLock);
    auto const it = _fileNames.find(key);
    if (it == _fileNames.end() || index < 0 || index >= (int)it->second.paths.size()) return YES;
    if (it->second.handle != h) return NO;   // removed and added again since
    LTFileNames &names = it->second;
    ++names.answers;
    if (!name) ++names.doubts;
    auto const open = names.renames.find(index);
    if (open != names.renames.end() && --open->second > 0) return NO;
    names.renames.erase(index);
    if (name) names.paths[index] = *name;
    names.isContentNameKnown = false;
    return YES;
}

- (void)dropIncompleteSuffix:(lt::torrent_handle const &)h file:(lt::file_index_t)index {
    std::string const key([self keyOf:h.info_hashes()].UTF8String);
    std::vector<std::string> const paths = [self namesOf:h key:key];
    int const file = static_cast<int>(index);
    if (file < (int)paths.size()) [self dropIncompleteSuffix:h key:key file:file path:paths[file]];
}

/// A file and its torrent finish at the same moment. The second time, the name is already the real one.
- (void)dropIncompleteSuffix:(lt::torrent_handle const &)h key:(std::string const &)key file:(int)index path:(std::string const &)path {
    std::string const name = displayPath(path);
    if (name != path) [self rename:h key:key file:index from:path to:name];
}

// Gives every complete file its real name.
- (void)dropIncompleteSuffixes:(lt::torrent_handle const &)h {
    std::shared_ptr<const lt::torrent_info> ti = h.torrent_file();
    if (!ti) return;
    lt::file_storage const &fs = ti->files();
    std::string const key([self keyOf:h.info_hashes()].UTF8String);
    std::vector<std::string> const paths = [self namesOf:h key:key];
    std::vector<std::int64_t> progress;
    h.file_progress(progress);
    for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
        int const index = static_cast<int>(i);
        if (index < (int)progress.size() && index < (int)paths.size() && progress[index] == fs.file_size(i)) {
            [self dropIncompleteSuffix:h key:key file:index path:paths[index]];
        }
    }
}

- (NSArray<LTFileInfo *> *)filesOf:(lt::torrent_handle const &)h info:(lt::torrent_info const &)ti {
    NSMutableArray<LTFileInfo *> *files = [NSMutableArray array];
    lt::file_storage const &fs = ti.files();   // for everything but the names
    std::vector<std::string> const paths = [self namesOf:h key:std::string([self keyOf:h.info_hashes()].UTF8String)];
    if ((int)paths.size() < fs.num_files()) return files;
    std::vector<std::int64_t> progress;
    h.file_progress(progress);
    std::vector<lt::download_priority_t> prios = h.get_file_priorities();
    std::vector<int> pieceAvail;
    h.piece_availability(pieceAvail);
    for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
        int idx = static_cast<int>(i);
        LTFileInfo *f = [LTFileInfo new];
        f.path = str(displayPath(paths[idx]));
        f.size = fs.file_size(i);
        f.isPadding = fs.pad_file_at(i);
        std::int64_t done = idx < (int)progress.size() ? progress[idx] : 0;
        f.progress = f.size > 0 ? (double)done / (double)f.size : 0.0;
        f.priority = idx < (int)prios.size() ? static_cast<int>(prios[idx]) : 4;
        f.availability = fileAvailability(fs, i, pieceAvail, f.progress);
        [files addObject:f];
    }
    return files;
}

- (LTSessionSnapshot *)refreshWithFilesFor:(NSSet<NSString *> *)fileHashes trackers:(BOOL)withTrackers {
    LTSessionSnapshot *snap = [LTSessionSnapshot new];
    snap.torrents = @[];
    snap.events = @[];
    snap.counters = @{};
    if (!_session) return snap;

    try {
        [self drainAlerts];
    } catch (...) {
        logBridgeException(_cmd);
    }

    std::unordered_map<std::string, lt::torrent_handle> handles;
    NSMutableArray<LTTorrentInfo *> *out = [NSMutableArray array];

    // One round trip to the session for all torrents. Asking each handle would take several per
    // torrent, and would show with a few hundred of them.
    std::vector<lt::torrent_status> all;
    std::set<std::string> hidden;
    try {
        all = _session->get_torrent_status([](lt::torrent_status const &) { return true; },
                                           lt::torrent_handle::query_distributed_copies | lt::torrent_handle::query_accurate_download_counters
                                           | lt::torrent_handle::query_last_seen_complete | lt::torrent_handle::query_torrent_file
                                           | lt::torrent_handle::query_name | lt::torrent_handle::query_save_path);
        _session->post_session_stats();
        std::lock_guard<std::mutex> guard(_stateLock);
        for (auto const &entry : _metadataFetches) hidden.insert(entry.first);
    } catch (...) {
        logBridgeException(_cmd);
    }
    lt::time_point const now = lt::clock_type::now();

    for (lt::torrent_status const &st : all) {
      // One torrent failing (typically: removed mid-snapshot) must not take the rest down.
      try {
        lt::torrent_handle const &h = st.handle;
        if (!h.is_valid()) continue;
        NSString *hash = [self keyOf:st.info_hashes];
        std::string const key(hash.UTF8String);
        if (hidden.count(key)) continue;
        handles[key] = h;

        LTTorrentInfo *t = [LTTorrentInfo new];
        t.infoHash = hash;
        t.name = st.name.empty() ? @"" : str(st.name);
        t.progress = st.progress;
        t.stateCode = stateCodeFor(st);
        t.sequential = bool(st.flags & lt::torrent_flags::sequential_download);
        t.downloadRate = st.download_payload_rate;
        t.uploadRate = st.upload_payload_rate;
        t.numSeeds = st.num_seeds;
        t.numSeedsTotal = st.list_seeds;
        t.numPeers = st.num_peers - st.num_seeds;
        t.numPeersTotal = st.list_peers - st.list_seeds;   // leechers only, to match numPeers
        t.downloaded = st.all_time_download;
        t.uploaded = st.all_time_upload;
        t.ratio = st.all_time_download > 0 ? (double)st.all_time_upload / (double)st.all_time_download : 0.0;
        t.seedingTime = (int64_t)st.seeding_duration.count();
        t.queuePosition = static_cast<int>(st.queue_position);
        t.availability = st.distributed_copies < 0 ? 0.0 : st.distributed_copies;
        t.savePath = str(st.save_path);

        std::shared_ptr<const lt::torrent_info> ti = st.torrent_file.lock();
        if (ti && !ti->is_valid()) ti = nullptr;   // a magnet has an empty one until its file list arrives
        t.size = ti ? ti->total_size() : st.total_wanted;
        t.sizeWanted = st.total_wanted;
        t.hasMetadata = ti != nullptr;
        t.isPrivate = ti && ti->priv();
        t.contentName = @"";
        if (ti && [self loadNames:h key:key]) {
            std::lock_guard<std::mutex> guard(_stateLock);
            if (auto const it = _fileNames.find(key); it != _fileNames.end()) {
                LTFileNames &names = it->second;
                if (!names.isContentNameKnown) {
                    std::string const root = rootFolder(names.paths);
                    names.contentName = !root.empty() ? root : names.paths.size() == 1 ? displayPath(names.paths[0]) : "";
                    names.isContentNameKnown = true;
                }
                t.contentName = str(names.contentName);
                t.fileCount = names.fileCount;
            }
        }
        t.superSeeding = bool(st.flags & lt::torrent_flags::super_seeding);
        t.dhtDisabled = bool(st.flags & lt::torrent_flags::disable_dht);
        t.pexDisabled = bool(st.flags & lt::torrent_flags::disable_pex);
        t.lsdDisabled = bool(st.flags & lt::torrent_flags::disable_lsd);
        t.forced = !(st.flags & lt::torrent_flags::auto_managed) && !(st.flags & lt::torrent_flags::paused);
        t.sessionDownloaded = st.total_payload_download;
        t.sessionUploaded = st.total_payload_upload;
        t.activeTime = (int64_t)st.active_duration.count();
        t.lastSeenComplete = (int64_t)st.last_seen_complete;
        auto const secondsAgo = [&](lt::time_point when) -> int64_t {
            return when.time_since_epoch().count() <= 0 || when > now ? -1 : lt::total_seconds(now - when);
        };
        int64_t const up = secondsAgo(st.last_upload), down = secondsAgo(st.last_download);
        t.idleSeconds = up < 0 ? down : down < 0 ? up : std::min(up, down);
        t.nextAnnounce = lt::total_seconds(st.next_announce);
        t.currentTracker = str(st.current_tracker);
        t.errorText = st.errc ? str(st.errc.message()) : @"";

        // General-tab metadata.
        if (st.info_hashes.has_v1()) { std::ostringstream o; o << st.info_hashes.v1; t.infoHashV1 = str(o.str()); }
        else t.infoHashV1 = @"";
        if (st.info_hashes.has_v2()) { std::ostringstream o; o << st.info_hashes.v2; t.infoHashV2 = str(o.str()); }
        else t.infoHashV2 = @"";
        if (ti) {
            t.comment = str(ti->comment());
            t.createdBy = str(ti->creator());
            t.creationDate = (int64_t)ti->creation_date();
            t.numPieces = ti->num_pieces();
            t.pieceLength = ti->piece_length();
        } else {
            t.comment = @"";
            t.createdBy = @"";
            t.creationDate = 0;
            t.numPieces = 0;
            t.pieceLength = 0;
        }
        t.piecesHave = st.num_pieces;
        t.wasted = st.total_failed_bytes + st.total_redundant_bytes;
        t.addedTime = (int64_t)st.added_time;
        t.completedTime = (int64_t)st.completed_time;
        t.connectionsCurrent = st.num_connections;
        t.connectionsLimit = st.connections_limit;
        bool const inFocus = [fileHashes containsObject:hash];
        if (withTrackers || inFocus) {
            t.downloadLimit = h.download_limit();
            t.uploadLimit = h.upload_limit();
        }

        if (ti && inFocus) {
            t.files = [self filesOf:h info:*ti];
        }

        if (withTrackers || inFocus) {
            NSMutableArray<LTTrackerInfo *> *trackers = [NSMutableArray array];
            for (lt::announce_entry const &ae : h.trackers()) {
                LTTrackerInfo *tr = [LTTrackerInfo new];
                tr.url = str(ae.url);
                tr.tier = ae.tier;
                fillTrackerStatus(tr, ae);
                [trackers addObject:tr];
            }
            t.trackers = trackers;
        }

        // Base the ETA on wanted bytes, so deselected (priority-0) files don't inflate it
        // and it agrees with the wanted-based progress bar (st.progress).
        int64_t remaining = st.total_wanted - st.total_wanted_done;
        t.etaSeconds = (st.download_payload_rate > 0 && remaining > 0)
            ? (int)(remaining / st.download_payload_rate) : -1;

        [out addObject:t];
      } catch (...) {
        logBridgeException(_cmd);
      }
    }
    snap.torrents = out;
    {
        std::lock_guard<std::mutex> guard(_stateLock);
        _handles.swap(handles);
        for (auto it = _fileNames.begin(); it != _fileNames.end();) it = it->second.handle.is_valid() ? std::next(it) : _fileNames.erase(it);
        snap.events = [_events copy];
        [_events removeAllObjects];
        NSMutableDictionary<NSString *, NSNumber *> *counters = [NSMutableDictionary dictionary];
        for (auto const &[name, value] : _counters) counters[str(name)] = @(value);
        snap.counters = counters;
    }

    try {
        lt::session_status ss = _session->status();
        snap.dhtNodes = ss.dht_nodes;
        snap.listening = _session->is_listening();
        snap.hasIncomingConnections = ss.has_incoming_connections;
        snap.downloadRate = ss.payload_download_rate;
        snap.uploadRate = ss.payload_upload_rate;
        snap.totalDownload = ss.total_payload_download;
        snap.totalUpload = ss.total_payload_upload;
    } catch (...) {
        logBridgeException(_cmd);
    }
    return snap;
}

- (void)applyOptions:(LTAddOptions *)options to:(lt::add_torrent_params &)params {
    // Added running → auto-managed so the queue can schedule it; added stopped → a plain
    // user-paused torrent outside the queue.
    if (options.startStopped) {
        params.flags &= ~lt::torrent_flags::auto_managed;
        params.flags |= lt::torrent_flags::paused;
    } else {
        params.flags |= lt::torrent_flags::auto_managed;
        params.flags &= ~lt::torrent_flags::paused;
        // Stops by itself once the files have been checked.
        if (options.stopCondition == 2) params.flags |= lt::torrent_flags::stop_when_ready;
    }
    if (options.maxConnections > 0) params.max_connections = options.maxConnections;
    if (options.maxUploads > 0) params.max_uploads = options.maxUploads;
    if (options.downloadLimit > 0) params.download_limit = options.downloadLimit;
    if (options.uploadLimit > 0) params.upload_limit = options.uploadLimit;
    int tier = 0;
    for (NSString *url in options.extraTrackers) {
        params.trackers.push_back(std::string(url.UTF8String));
        params.tracker_tiers.push_back(tier++);
    }
    if (options.sequential) params.flags |= lt::torrent_flags::sequential_download;
    if (options.skipHashCheck) params.flags |= lt::torrent_flags::seed_mode;
    params.storage_mode = options.preallocate ? lt::storage_mode_allocate : lt::storage_mode_sparse;

    if (options.filePriorities.count > 0) {
        std::vector<lt::download_priority_t> prios;
        prios.reserve(options.filePriorities.count);
        for (NSNumber *n in options.filePriorities) {
            prios.push_back(lt::download_priority_t(static_cast<std::uint8_t>(n.intValue)));
        }
        params.file_priorities = std::move(prios);
    }

    std::string save = options.savePath.length > 0 ? std::string(options.savePath.UTF8String) : _defaultSavePath;
    [[NSFileManager defaultManager] createDirectoryAtPath:str(save) withIntermediateDirectories:YES attributes:nil error:nil];
    params.save_path = save;
}

// Decides every file's name before the torrent starts: the content layout, and the suffix for
// files that still have to be downloaded. Used for .torrent adds (metadata known up front).
- (void)applyLayout:(int)layout toParams:(lt::add_torrent_params &)params {
    if (!params.ti) return;
    bool const suffix = _appendIncompleteSuffix && !(params.flags & lt::torrent_flags::seed_mode);
    if (layout == 0 && !suffix) return;
    lt::file_storage const &fs = params.ti->files();
    std::string const root = rootFolder(filePaths(fs)), name = fs.name();
    for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
        std::string const original = fs.file_path(i);
        std::string path = layoutPath(original, root, name, layout, fs.num_files());
        // A file that is already there keeps its name, so that the check finds it.
        if (suffix && !fs.pad_file_at(i)
            && ![[NSFileManager defaultManager] fileExistsAtPath:[str(params.save_path) stringByAppendingPathComponent:str(path)]]) {
            path += kIncompleteSuffix;
        }
        if (path != original) params.renamed_files[i] = path;
    }
}

// Same, for a magnet whose metadata only just arrived: rename the live files in place. Files
// that turn out to be complete get their name back when the check is done.
- (void)applyLayout:(int)layout toHandle:(lt::torrent_handle const &)h {
    bool const suffix = _appendIncompleteSuffix;
    if (layout == 0 && !suffix) return;
    std::shared_ptr<const lt::torrent_info> ti = h.torrent_file();
    if (!ti) return;
    lt::file_storage const &fs = ti->files();
    std::string const key([self keyOf:h.info_hashes()].UTF8String);
    std::vector<std::string> const paths = [self namesOf:h key:key];
    if ((int)paths.size() < fs.num_files()) return;
    std::string const root = rootFolder(paths), name = fs.name();
    for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
        if (fs.pad_file_at(i)) continue;
        std::string const &original = paths[static_cast<int>(i)];
        std::string path = layoutPath(original, root, name, layout, fs.num_files());
        if (suffix) path += kIncompleteSuffix;
        if (path != original) [self rename:h key:key file:static_cast<int>(i) from:original to:path];
    }
}

- (LTSourceInfo *)parseSource:(NSString *)source isFile:(BOOL)isFile {
    LTSourceInfo *info = [LTSourceInfo new];
    info.valid = NO;
    info.hasMetadata = NO;
    info.infoHash = @"";
    info.infoHashV1 = @"";
    info.infoHashV2 = @"";
    info.name = @"";
    info.comment = @"";
    info.totalSize = 0;
    info.creationDate = 0;
    info.trackers = @[];
    info.files = @[];
    if (source.length == 0) return info;

    NSMutableArray<NSString *> *trackers = [NSMutableArray array];
    lt::error_code ec;
    try {
    if (isFile) {
        auto ti = std::make_shared<lt::torrent_info>(std::string(source.UTF8String), ec);
        if (ec) return info;
        lt::info_hash_t const &ih = ti->info_hashes();
        info.infoHash = [self keyOf:ih];
        if (ih.has_v1()) { std::ostringstream o; o << ih.v1; info.infoHashV1 = str(o.str()); }
        if (ih.has_v2()) { std::ostringstream o; o << ih.v2; info.infoHashV2 = str(o.str()); }
        info.name = str(ti->name());
        info.comment = str(ti->comment());
        info.totalSize = ti->total_size();
        info.creationDate = (int64_t)ti->creation_date();
        info.hasMetadata = YES;
        info.isPrivate = ti->priv();
        for (lt::announce_entry const &ae : ti->trackers()) [trackers addObject:str(ae.url)];

        lt::file_storage const &fs = ti->files();
        NSMutableArray<LTFileInfo *> *files = [NSMutableArray array];
        for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
            LTFileInfo *f = [LTFileInfo new];
            f.path = str(fs.file_path(i));
            f.size = fs.file_size(i);
            f.isPadding = fs.pad_file_at(i);
            f.progress = 0;
            f.priority = 4;
            f.availability = 0;
            [files addObject:f];
        }
        info.files = files;
    } else {
        lt::add_torrent_params p = lt::parse_magnet_uri(source.UTF8String, ec);
        if (ec) return info;
        info.infoHash = [self keyOfNew:p.info_hashes adding:NO];
        if (p.info_hashes.has_v1()) { std::ostringstream o; o << p.info_hashes.v1; info.infoHashV1 = str(o.str()); }
        if (p.info_hashes.has_v2()) { std::ostringstream o; o << p.info_hashes.v2; info.infoHashV2 = str(o.str()); }
        info.name = str(p.name);
        for (std::string const &u : p.trackers) [trackers addObject:str(u)];
    }
    } catch (...) {
        logBridgeException(_cmd);
        return info;   // still marked invalid
    }
    info.trackers = trackers;
    info.valid = YES;
    return info;
}

+ (LTQBittorrentEntry *)readQBittorrentResume:(NSString *)resumePath metadata:(NSString *)torrentPath {
    try {
        NSData *resume = [NSData dataWithContentsOfFile:resumePath];
        lt::add_torrent_params params;
        if (!readQBittorrentParams(resume, torrentPath, params)) return nil;

        lt::error_code ec;
        lt::bdecode_node root = lt::bdecode(lt::span<char const>(static_cast<char const *>(resume.bytes), (long)resume.length), ec);
        if (ec || root.type() != lt::bdecode_node::dict_t) return nil;
        auto text = [&](char const *key) { return str(std::string(root.dict_find_string_value(key))); };

        LTQBittorrentEntry *entry = [LTQBittorrentEntry new];
        entry.infoHash = hashString(params.info_hashes);
        entry.customName = text("qBt-name");
        entry.hasMetadata = params.ti != nullptr;
        entry.name = entry.customName.length > 0 ? entry.customName : params.ti ? str(params.ti->name()) : str(params.name);
        entry.size = params.ti ? params.ti->total_size() : 0;
        entry.progress = params.ti && params.ti->num_pieces() > 0
            ? std::min(1.0, (double)params.have_pieces.count() / params.ti->num_pieces()) : 0.0;
        // Paused and still auto-managed means waiting in the queue, not stopped by a person.
        entry.stopped = (params.flags & lt::torrent_flags::paused) && !(params.flags & lt::torrent_flags::auto_managed);
        entry.currentPath = str(params.save_path);
        entry.finalPath = text("qBt-savePath");
        entry.category = text("qBt-category");
        entry.firstLastPiecePriority = root.dict_find_int_value("qBt-firstLastPiecePriority") != 0;
        entry.ratioLimitThousandths = (int)root.dict_find_int_value("qBt-ratioLimit", -2000);
        entry.seedingTimeLimitMinutes = (int)root.dict_find_int_value("qBt-seedingTimeLimit", -2);
        NSMutableArray<NSString *> *tags = [NSMutableArray array];
        if (lt::bdecode_node list = root.dict_find_list("qBt-tags")) {
            for (int i = 0; i < list.list_size(); ++i) [tags addObject:str(std::string(list.list_string_value_at(i)))];
        }
        entry.tags = tags;
        return entry;
    } catch (...) {
        logBridgeException(_cmd);
        return nil;
    }
}

- (NSString *)importQBittorrentResume:(NSString *)resumePath metadata:(NSString *)torrentPath stopped:(BOOL)stopped {
    try {
        lt::add_torrent_params params;
        if (!_session || !readQBittorrentParams([NSData dataWithContentsOfFile:resumePath], torrentPath, params)) return nil;
        std::string const key([self keyOfNew:params.info_hashes adding:YES].UTF8String);
        if (stopped) {
            params.flags |= lt::torrent_flags::paused;
            params.flags &= ~lt::torrent_flags::auto_managed;
        } else {
            params.flags &= ~lt::torrent_flags::paused;
        }
        params.flags &= ~lt::torrent_flags::stop_when_ready;
        params.flags |= lt::torrent_flags::need_save_resume;   // so it is written to our own folder at once
        if (params.save_path.empty()) params.save_path = _defaultSavePath;
        {
            std::lock_guard<std::mutex> guard(_stateLock);
            if (_handles.count(key)) return nil;
            _removed.erase(key);
        }
        _session->async_add_torrent(std::move(params));
        return str(key);
    } catch (...) {
        logBridgeException(_cmd);
        return nil;
    }
}

- (void)addTrackers:(NSString *)infoHash urls:(NSArray<NSString *> *)urls {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return;
        std::set<std::string> existing;
        for (lt::announce_entry const &ae : h.trackers()) existing.insert(ae.url);
        for (NSString *u in urls) {
            std::string url(u.UTF8String);
            if (url.empty() || existing.count(url)) continue;
            h.add_tracker(lt::announce_entry(url));
            existing.insert(url);
        }
        h.force_reannounce();
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)removeTrackers:(NSString *)infoHash urls:(NSArray<NSString *> *)urls {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return;
        std::set<std::string> doomed;
        for (NSString *u in urls) doomed.insert(std::string(u.UTF8String));
        std::vector<lt::announce_entry> kept;
        for (lt::announce_entry const &ae : h.trackers()) if (!doomed.count(ae.url)) kept.push_back(ae);
        h.replace_trackers(kept);
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (LTTorrentDetail *)detailFor:(NSString *)infoHash {
    LTTorrentDetail *detail = [LTTorrentDetail new];
    detail.webSeeds = @[];
    detail.pieceStates = [NSData data];
    detail.pieceAvailability = [NSData data];
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return detail;

        NSMutableArray<NSString *> *seeds = [NSMutableArray array];
        for (std::string const &u : h.url_seeds()) [seeds addObject:str(u)];
        detail.webSeeds = seeds;

        std::shared_ptr<const lt::torrent_info> ti = h.torrent_file();
        if (!ti) return detail;
        lt::torrent_status st = h.status(lt::torrent_handle::query_pieces);
        int const count = ti->num_pieces();
        // A seeding torrent may report an empty bitfield; it has everything.
        std::vector<std::uint8_t> states(count, st.is_seeding ? 1 : 0);
        if (!st.is_seeding) {
            for (int i = 0; i < count && i < (int)st.pieces.size(); ++i) {
                if (st.pieces.get_bit(lt::piece_index_t(i))) states[i] = 1;
            }
            for (lt::partial_piece_info const &p : h.get_download_queue()) {
                int i = static_cast<int>(p.piece_index);
                if (i >= 0 && i < count && states[i] == 0) states[i] = 2;
            }
        }
        detail.pieceStates = [NSData dataWithBytes:states.data() length:states.size()];

        std::vector<int> avail;
        h.piece_availability(avail);
        std::vector<std::uint8_t> capped;
        capped.reserve(avail.size());
        for (int a : avail) capped.push_back((std::uint8_t)std::min(std::max(a, 0), 255));
        detail.pieceAvailability = [NSData dataWithBytes:capped.data() length:capped.size()];
    } catch (...) {
        logBridgeException(_cmd);
    }
    return detail;
}

- (NSArray<LTPeerInfo *> *)peersFor:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (!h.is_valid()) return @[];
    std::vector<lt::peer_info> peers;
    try {
        h.get_peer_info(peers);
    } catch (...) {
        logBridgeException(_cmd);
        return @[];
    }
    NSMutableArray<LTPeerInfo *> *out = [NSMutableArray arrayWithCapacity:peers.size()];
    for (lt::peer_info const &p : peers) {
        LTPeerInfo *pi = [LTPeerInfo new];
        pi.ip = str(p.ip.address().to_string());
        pi.port = p.ip.port();
        pi.client = str(p.client);
        pi.flags = peerFlags(p);
        pi.connection = peerConnection(p);
        pi.progress = p.progress;
        pi.downSpeed = p.down_speed;
        pi.upSpeed = p.up_speed;
        pi.downloaded = p.total_download;
        pi.uploaded = p.total_upload;
        [out addObject:pi];
    }
    return out;
}

- (BOOL)exportTorrent:(NSString *)infoHash toPath:(NSString *)path {
    return [[self torrentData:infoHash] writeToFile:path atomically:YES];
}

- (void)setFirstLastPiecePriority:(NSString *)infoHash enabled:(BOOL)enabled {
    std::lock_guard<std::mutex> order(_priorityLock);
    {
        std::lock_guard<std::mutex> guard(_stateLock);
        if (enabled) _firstLast.insert(std::string(infoHash.UTF8String));
        else _firstLast.erase(std::string(infoHash.UTF8String));
    }
    [self applyFirstLast:infoHash enabled:enabled];
}

/// With _priorityLock held, so that the last one who asks is also the last one to set them.
- (void)applyFirstLast:(NSString *)infoHash enabled:(BOOL)enabled {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return;
        std::shared_ptr<const lt::torrent_info> ti = h.torrent_file();
        if (!ti) return;
        lt::file_storage const &fs = ti->files();
        std::vector<lt::download_priority_t> prios = h.get_file_priorities();
        for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
            int idx = static_cast<int>(i);
            if (fs.file_size(i) == 0 || fs.pad_file_at(i)) continue;
            lt::download_priority_t filePr = idx < (int)prios.size() ? prios[idx] : lt::download_priority_t(4);
            if (filePr == lt::dont_download) continue;   // never touch a deselected file
            // Enabling boosts the boundary pieces; disabling restores them to the file's own
            // priority (not a hardcoded 4) so they rejoin normal scheduling without being forced.
            lt::download_priority_t pr = enabled ? lt::download_priority_t(7) : filePr;
            lt::peer_request first = fs.map_file(i, 0, 0);
            lt::peer_request last = fs.map_file(i, fs.file_size(i) - 1, 0);
            h.piece_priority(first.piece, pr);
            h.piece_priority(last.piece, pr);
        }
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)addMagnet:(NSString *)uri options:(LTAddOptions *)options {
    try {
        if (!_session || uri.length == 0) return;
        lt::error_code ec;
        lt::add_torrent_params params = lt::parse_magnet_uri(uri.UTF8String, ec);
        if (ec) return;
        [self applyOptions:options to:params];
        std::string const key([self keyOfNew:params.info_hashes adding:YES].UTF8String);
        // No file list yet for a magnet — defer the layout until metadata_received.
        {
            std::lock_guard<std::mutex> guard(_stateLock);
            _removed.erase(key);
            // From an earlier time that it was here, and removed before its file list came.
            _pendingLayout.erase(key);
            _stopOnMetadata.erase(key);
            if (options.contentLayout != 0) _pendingLayout[key] = options.contentLayout;
            if (options.stopCondition == 1 && !options.startStopped) {
                _stopOnMetadata.insert(key);
                // Downloads nothing but the file list, however fast the peers are.
                params.flags |= lt::torrent_flags::upload_mode;
            }
        }
        [self cancelMetadataFetch:str(key)];
        [self remember:str(key) of:params.info_hashes];   // the fetch took it along
        _session->async_add_torrent(std::move(params));
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)addTorrentFile:(NSString *)path options:(LTAddOptions *)options {
    try {
        if (!_session || path.length == 0) return;
        lt::error_code ec;
        auto ti = std::make_shared<lt::torrent_info>(std::string(path.UTF8String), ec);
        if (ec) return;
        lt::add_torrent_params params;
        params.ti = ti;
        [self applyOptions:options to:params];
        [self applyLayout:options.contentLayout toParams:params];
        {
            std::lock_guard<std::mutex> guard(_stateLock);
            _removed.erase(std::string([self keyOf:ti->info_hashes()].UTF8String));
        }
        NSString *key = [self keyOf:ti->info_hashes()];
        [self cancelMetadataFetch:key];
        if (ti->info_hashes().has_v1() && ti->info_hashes().has_v2()) [self remember:key of:ti->info_hashes()];   // the fetch took it along
        _session->async_add_torrent(std::move(params));
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)pause:(NSString *)infoHash {
    try {
        // A real user stop: drop out of the auto-managed queue and pause, so the session
        // doesn't immediately re-activate it.
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) {
            h.unset_flags(lt::torrent_flags::auto_managed);
            h.pause();
        }
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)resume:(NSString *)infoHash {
    try {
        // Rejoin the queue: auto-managed + resume lets the session schedule it by the limits.
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) {
            h.set_flags(lt::torrent_flags::auto_managed);
            h.resume();
        }
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)queueTop:(NSString *)infoHash {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) h.queue_position_top();
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)queueUp:(NSString *)infoHash {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) h.queue_position_up();
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)queueDown:(NSString *)infoHash {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) h.queue_position_down();
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)queueBottom:(NSString *)infoHash {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) h.queue_position_bottom();
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)forceStart:(NSString *)infoHash {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) {
            h.unset_flags(lt::torrent_flags::auto_managed);
            h.resume();
        }
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)forceRecheck:(NSString *)infoHash {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) h.force_recheck();
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)forceReannounce:(NSString *)infoHash {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) h.force_reannounce();
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)remove:(NSString *)infoHash files:(LTRemovedFiles)files {
    try {
        if (!_session) return;
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) {
            // Hybrid torrents saved before keys preferred the v1 hash have a .fastresume under
            // their old (truncated v2) name; delete that too or they'd reload next launch.
            NSMutableSet<NSString *> *names = [NSMutableSet setWithObject:infoHash];
            try {
                [names addObject:legacyHashString(h.info_hashes())];
                [names addObject:hashString(h.info_hashes())];
                [self forgetKeyOf:h.info_hashes()];
            } catch (...) {}
            {
                std::lock_guard<std::mutex> guard(_stateLock);
                for (NSString *name in names) _removed.insert(std::string(name.UTF8String));
                _handles.erase(std::string(infoHash.UTF8String));
                _firstLast.erase(std::string(infoHash.UTF8String));
            }
            for (NSString *name in names) {
                NSString *path = [str(_resumeDir) stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"fastresume"]];
                [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
            }
            if (files == LTRemovedFilesTrash) [self noteLeavingFiles:h key:std::string(infoHash.UTF8String)];
            {
                std::lock_guard<std::mutex> guard(_stateLock);
                _fileNames.erase(std::string(infoHash.UTF8String));
            }
            _session->remove_torrent(h, files == LTRemovedFilesErase ? lt::session::delete_files
                                        : files == LTRemovedFilesTrash ? lt::session::delete_partfile : lt::remove_flags_t{});
        }
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)noteLeavingFiles:(lt::torrent_handle const &)h key:(std::string const &)key {
    // Renames that are on their way end before the files are closed. Looked up before the names, so that one
    // that ends in between is in there. Only a file with one of them: when that one is refused, the file is
    // still where it was. With more, nobody knows where it stops, and at the last name may be another file.
    std::map<int, std::string> asked;
    {
        std::lock_guard<std::mutex> guard(_stateLock);
        if (auto const it = _fileNames.find(key); it != _fileNames.end() && it->second.handle == h) {
            for (auto const &rename : it->second.renames) if (rename.second == 1) asked[rename.first] = it->second.paths[rename.first];
        }
    }
    // The names as they are on the disk right now, copied.
    std::shared_ptr<lt::torrent_info const> const ti = [self copyOfInfo:h];
    if (!ti) return;   // no file list yet, so no files
    lt::torrent_status const status = h.status(lt::torrent_handle::query_save_path | lt::torrent_handle::query_name);
    lt::file_storage const &fs = ti->files();
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    for (lt::file_index_t i : fs.file_range()) {
        if (!fs.pad_file_at(i)) [paths addObject:str(fs.file_path(i, status.save_path))];
    }
    // Not a file without any data: under its new name there may be a file of somebody else.
    NSMutableDictionary<NSString *, NSString *> *renamed = [NSMutableDictionary dictionary];
    if (!asked.empty()) {
        std::vector<std::int64_t> progress;
        h.file_progress(progress);
        for (auto const &[file, path] : asked) {
            if (file >= (int)progress.size() || progress[file] == 0) continue;
            NSString *to = str(path);
            renamed[str(fs.file_path(lt::file_index_t(file), status.save_path))] = to.absolutePath ? to : [str(status.save_path) stringByAppendingPathComponent:to];
        }
    }
    LTLeavingFiles leaving{h, str(status.name), str(status.save_path), paths, renamed, std::chrono::steady_clock::now() + std::chrono::seconds(10)};
    std::lock_guard<std::mutex> guard(_stateLock);
    _leaving.push_back(leaving);
}

- (void)trashClosedFiles {
    std::lock_guard<std::mutex> trash(_trashLock);
    std::vector<LTLeavingFiles> ready;
    {
        std::lock_guard<std::mutex> guard(_stateLock);
        auto const now = std::chrono::steady_clock::now();
        auto const waiting = std::stable_partition(_leaving.begin(), _leaving.end(),
                                                   [&](LTLeavingFiles const &files) { return !files.closed && files.deadline > now; });
        ready.assign(waiting, _leaving.end());
        _leaving.erase(waiting, _leaving.end());
    }
    for (LTLeavingFiles const &files : ready) {
        NSMutableArray<NSString *> *paths = [NSMutableArray array];
        for (NSString *path in files.paths) {
            NSString *renamed = files.renamed[path];
            [paths addObject:renamed && ![[NSFileManager defaultManager] fileExistsAtPath:path] ? renamed : path];
        }
        if (NSError *error = moveToTrash(paths, files.folder)) {
            [self note:LTEventFilesLeft level:LTLogWarning hash:nil
               message:[NSString stringWithFormat:@"The files of \u201C%@\u201D are still in %@. %@", files.name, files.folder, error.localizedDescription]];
        } else {
            [self note:LTEventLog level:LTLogNormal hash:nil message:[NSString stringWithFormat:@"In the Trash: \u201C%@\u201D", files.name]];
        }
    }
}

- (BOOL)hasLeavingFiles {
    std::lock_guard<std::mutex> guard(_stateLock);
    return !_leaving.empty();
}

- (void)finishRemovals {
    try {
        {
            std::lock_guard<std::mutex> trash(_trashLock);   // the poll may be moving files right now
            if (!_session || ![self hasLeavingFiles]) return;
        }
        auto const deadline = std::chrono::steady_clock::now() + std::chrono::seconds(3);
        while ([self hasLeavingFiles] && std::chrono::steady_clock::now() < deadline) {
            _session->wait_for_alert(std::chrono::milliseconds(50));
            [self drainAlerts];
        }
        {
            std::lock_guard<std::mutex> guard(_stateLock);
            for (LTLeavingFiles &files : _leaving) files.closed = true;   // closed or not, waiting longer won't help
        }
        [self trashClosedFiles];
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)setLocation:(NSString *)infoHash path:(NSString *)path {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid() && path.length > 0) {
            [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
            h.move_storage(std::string(path.UTF8String));
        }
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)setSequential:(NSString *)infoHash enabled:(BOOL)enabled {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return;
        if (enabled) h.set_flags(lt::torrent_flags::sequential_download);
        else h.unset_flags(lt::torrent_flags::sequential_download);
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)setFilePriority:(NSString *)infoHash fileIndex:(int)index priority:(int)priority {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) {
            h.file_priority(lt::file_index_t(index), lt::download_priority_t(static_cast<std::uint8_t>(priority)));
        }
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)renameFile:(NSString *)infoHash fileIndex:(int)index toPath:(NSString *)newPath {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid() && newPath.length > 0) {
            std::string const key(infoHash.UTF8String);
            if (![self loadNames:h key:key]) return;
            std::string current;
            {
                std::lock_guard<std::mutex> guard(_stateLock);
                auto const it = _fileNames.find(key);
                if (it == _fileNames.end() || index < 0 || index >= (int)it->second.paths.size()) return;
                current = it->second.paths[index];
            }
            std::string const suffix = displayPath(current) == current ? "" : kIncompleteSuffix;
            [self rename:h key:key file:index from:current to:std::string(newPath.UTF8String) + suffix];
        }
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)setDownloadLimit:(NSString *)infoHash bytesPerSecond:(int)limit {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) h.set_download_limit(limit);
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)setUploadLimit:(NSString *)infoHash bytesPerSecond:(int)limit {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (h.is_valid()) h.set_upload_limit(limit);
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)applySettings:(LTSessionConfig *)c {
    try {
        if (!_session) return;
        using sp_t = lt::settings_pack;
        __block lt::settings_pack sp;

        std::ostringstream iface;
        iface << "0.0.0.0:" << c.listenPort << ",[::]:" << c.listenPort;
        sp.set_str(sp_t::listen_interfaces, iface.str());

        sp.set_bool(sp_t::enable_upnp, c.portForwarding);
        sp.set_bool(sp_t::enable_natpmp, c.portForwarding);

        sp.set_int(sp_t::download_rate_limit, c.downloadLimit);
        sp.set_int(sp_t::upload_rate_limit, c.uploadLimit);
        sp.set_bool(sp_t::rate_limit_ip_overhead, c.rateLimitOverhead);
        sp.set_int(sp_t::connections_limit, c.maxConnections > 0 ? c.maxConnections : 200);
        sp.set_int(sp_t::unchoke_slots_limit, c.maxUploads);

        sp.set_bool(sp_t::enable_dht, c.enableDHT);
        sp.set_bool(sp_t::enable_lsd, c.enableLSD);
        sp.set_bool(sp_t::anonymous_mode, c.anonymousMode);

        if (c.queueingEnabled) {
            sp.set_int(sp_t::active_downloads, c.maxActiveDownloads);
            sp.set_int(sp_t::active_seeds, c.maxActiveUploads);
            sp.set_int(sp_t::active_limit, c.maxActiveTotal);
        } else {
            sp.set_int(sp_t::active_downloads, -1);
            sp.set_int(sp_t::active_seeds, -1);
            sp.set_int(sp_t::active_limit, -1);
        }

        int policy, level;
        switch (c.encryptionMode) {
            case 1: policy = sp_t::pe_forced;   level = sp_t::pe_rc4;  break;  // require
            case 2: policy = sp_t::pe_disabled; level = sp_t::pe_both; break;  // disable
            default: policy = sp_t::pe_enabled; level = sp_t::pe_both; break;  // prefer
        }
        sp.set_int(sp_t::out_enc_policy, policy);
        sp.set_int(sp_t::in_enc_policy, policy);
        sp.set_int(sp_t::allowed_enc_level, level);

        _appendIncompleteSuffix = c.appendIncompleteSuffix;

        // Everything else goes by libtorrent's own setting names, chosen on the Swift side.
        [c.settings enumerateKeysAndObjectsUsingBlock:^(NSString *name, id value, BOOL *) {
            int const setting = lt::setting_by_name(name.UTF8String);
            if (setting < 0) { NSLog(@"[LTEngineBridge] no setting named %@", name); return; }
            switch (setting & sp_t::type_mask) {
                case sp_t::string_type_base: sp.set_str(setting, [value UTF8String]); break;
                case sp_t::int_type_base: sp.set_int(setting, [value intValue]); break;
                case sp_t::bool_type_base: sp.set_bool(setting, [value boolValue]); break;
            }
        }];
        _session->apply_settings(sp);

        // The global peer class carries the rate limit, and every peer belongs to it. To make
        // the limit apply (or not) to µTP, we add/remove the global class from µTP sockets via
        // the peer-class *type* filter — which, unlike the IP-based peer-class filter, can
        // remove a class from a socket type. Start from the current filter to keep its defaults.
        lt::peer_class_type_filter typeFilter = _session->get_peer_class_type_filter();
        using tf_t = lt::peer_class_type_filter;
        auto const global = lt::session_handle::global_peer_class_id;
        if (c.rateLimitUTP) {
            typeFilter.allow(tf_t::utp_socket, global);
            typeFilter.allow(tf_t::ssl_utp_socket, global);
        } else {
            typeFilter.disallow(tf_t::utp_socket, global);
            typeFilter.disallow(tf_t::ssl_utp_socket, global);
        }
        _session->set_peer_class_type_filter(typeFilter);

        // LAN rate limiting via the IP-based peer-class filter. Every address is mapped to the
        // global (rate-limited) class. Local ranges are mapped to the *local* peer class; since
        // ip_filter rules replace per range (access(x) == flags), that drops the global class
        // for local peers when we don't want to limit them — and includes it when we do.
        lt::ip_filter classFilter;
        std::uint32_t const globalBit = 1u << static_cast<std::uint32_t>(lt::session_handle::global_peer_class_id);
        std::uint32_t const localBit  = 1u << static_cast<std::uint32_t>(lt::session_handle::local_peer_class_id);
        std::uint32_t const localFlags = c.rateLimitLAN ? (globalBit | localBit) : localBit;
        classFilter.add_rule(lt::make_address("0.0.0.0"), lt::make_address("255.255.255.255"), globalBit);
        classFilter.add_rule(lt::make_address("::"), lt::make_address("ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"), globalBit);
        auto lanRule = [&](char const *lo, char const *hi) {
            classFilter.add_rule(lt::make_address(lo), lt::make_address(hi), localFlags);
        };
        lanRule("10.0.0.0", "10.255.255.255");        // private
        lanRule("172.16.0.0", "172.31.255.255");      // private
        lanRule("192.168.0.0", "192.168.255.255");    // private
        lanRule("169.254.0.0", "169.254.255.255");    // link-local
        lanRule("127.0.0.0", "127.255.255.255");      // loopback
        lanRule("::1", "::1");                          // IPv6 loopback
        lanRule("fc00::", "fdff:ffff:ffff:ffff:ffff:ffff:ffff:ffff");  // IPv6 unique-local
        lanRule("fe80::", "febf:ffff:ffff:ffff:ffff:ffff:ffff:ffff");  // IPv6 link-local
        _session->set_peer_class_filter(classFilter);
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (NSString *)magnetLinkFor:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (!h.is_valid()) return nil;
    try {
        return str(lt::make_magnet_uri(h));
    } catch (...) {
        logBridgeException(_cmd);
        return nil;
    }
}

- (void)saveAllResumeData {
    try {
        if (!_session) return;
        for (lt::torrent_handle const &h : _session->get_torrents()) {
            if (h.is_valid() && h.in_session()) {
                [self requestSave:h flags:lt::torrent_handle::save_info_dict | lt::torrent_handle::only_if_modified];
            }
        }
    } catch (...) {
        logBridgeException(_cmd);
    }
}

- (void)flushResumeData {
    try {
        if (!_session) return;
        [self finishRemovals];
        [self saveAllResumeData];
        // save_resume_data is asynchronous: the data only exists once its alert is popped. Keep
        // draining until every outstanding request is answered, bounded so quitting can't hang.
        auto const deadline = std::chrono::steady_clock::now() + std::chrono::seconds(4);
        while (_pendingSaves.load() > 0 && std::chrono::steady_clock::now() < deadline) {
            _session->wait_for_alert(std::chrono::milliseconds(100));
            [self drainAlerts];
        }
        std::vector<char> const state = lt::write_session_params_buf(_session->session_state(lt::session_handle::save_dht_state),
                                                                     lt::session_handle::save_dht_state);
        [[NSData dataWithBytes:state.data() length:state.size()] writeToFile:str(_sessionStatePath) atomically:YES];
    } catch (...) {
        logBridgeException(_cmd);
    }
}

@end
