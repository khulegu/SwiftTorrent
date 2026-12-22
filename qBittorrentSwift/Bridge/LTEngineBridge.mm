#import "LTEngineBridge.h"

#include <libtorrent/session.hpp>
#include <libtorrent/settings_pack.hpp>
#include <libtorrent/add_torrent_params.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/torrent_handle.hpp>
#include <libtorrent/torrent_status.hpp>
#include <libtorrent/torrent_info.hpp>
#include <libtorrent/file_storage.hpp>
#include <libtorrent/announce_entry.hpp>
#include <libtorrent/peer_info.hpp>
#include <libtorrent/peer_class_type_filter.hpp>
#include <libtorrent/ip_filter.hpp>
#include <libtorrent/address.hpp>
#include <libtorrent/alert.hpp>
#include <libtorrent/alert_types.hpp>
#include <libtorrent/session_status.hpp>
#include <libtorrent/info_hash.hpp>
#include <libtorrent/write_resume_data.hpp>
#include <libtorrent/read_resume_data.hpp>
#include <libtorrent/create_torrent.hpp>
#include <libtorrent/bencode.hpp>
#include <libtorrent/storage_defs.hpp>
#include <libtorrent/span.hpp>
#include <libtorrent/version.hpp>

// Force the header-only Boost.Asio SSL error category into this TU; libtorrent (built
// with TORRENT_USE_OPENSSL) references it but doesn't export it from its dylib.
#include <boost/asio/ssl/error.hpp>

#include <memory>
#include <string>
#include <sstream>
#include <set>
#include <unordered_map>
#include <vector>

// session::status() and the *_notification masks are deprecated in 2.0 but remain the
// simplest source of global stats / a working alert mask.
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

@implementation LTFileInfo @end
@implementation LTTrackerInfo @end
@implementation LTTorrentInfo @end
@implementation LTPeerInfo @end
@implementation LTSessionSnapshot @end
@implementation LTAddOptions @end
@implementation LTSessionConfig @end
@implementation LTSourceInfo @end

namespace {

NSString *hashString(lt::info_hash_t const &ih) {
    std::ostringstream oss;
    oss << ih.get_best();
    return [NSString stringWithUTF8String:oss.str().c_str()];
}

NSString *str(std::string const &s) {
    return [NSString stringWithUTF8String:s.c_str()];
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

int stateCodeFor(lt::torrent_status const &st) {
    if (st.errc) return 7;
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
std::string rootFolder(lt::file_storage const &fs) {
    if (fs.num_files() == 0) return "";
    std::string first = fs.file_path(lt::file_index_t(0));
    auto slash = first.find('/');
    if (slash == std::string::npos) return "";
    std::string root = first.substr(0, slash);
    for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
        std::string p = fs.file_path(i);
        if (p.size() <= root.size() || p.compare(0, root.size(), root) != 0 || p[root.size()] != '/')
            return "";
    }
    return root;
}
}  // namespace

@implementation LTEngineBridge {
    std::unique_ptr<lt::session> _session;
    std::unordered_map<std::string, lt::torrent_handle> _handles;
    std::unordered_map<std::string, int> _pendingLayout;   // magnet info-hash → layout, until metadata
    std::string _defaultSavePath;
    std::string _resumeDir;
}

+ (NSString *)libtorrentVersion {
    return [NSString stringWithUTF8String:lt::version()];
}

- (instancetype)initWithDefaultSavePath:(NSString *)savePath {
    self = [super init];
    if (self) {
        _defaultSavePath = std::string(savePath.UTF8String);
        [self prepareResumeDirectory];

        lt::settings_pack sp;
        sp.set_str(lt::settings_pack::listen_interfaces, "0.0.0.0:6881");
        sp.set_str(lt::settings_pack::user_agent, "QbittorrentSwift/0.1 libtorrent/" LIBTORRENT_VERSION);
        sp.set_bool(lt::settings_pack::enable_dht, true);
        sp.set_bool(lt::settings_pack::enable_lsd, true);
        sp.set_int(lt::settings_pack::alert_mask,
                   lt::alert::error_notification | lt::alert::storage_notification | lt::alert::status_notification);
        _session = std::make_unique<lt::session>(sp);

        [self loadSavedTorrents];
    }
    return self;
}

- (void)prepareResumeDirectory {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = [paths.firstObject stringByAppendingPathComponent:@"QbittorrentSwift/resume"];
    [[NSFileManager defaultManager] createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:nil];
    _resumeDir = std::string(base.UTF8String);
}

- (void)loadSavedTorrents {
    NSString *dir = str(_resumeDir);
    NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
    for (NSString *file in files) {
        if (![file.pathExtension isEqualToString:@"fastresume"]) continue;
        NSData *data = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:file]];
        if (!data) continue;
        lt::error_code ec;
        lt::add_torrent_params params =
            lt::read_resume_data(lt::span<char const>(static_cast<char const *>(data.bytes), (long)data.length), ec);
        if (ec) continue;
        _session->async_add_torrent(std::move(params));
    }
}

- (lt::torrent_handle)handleFor:(NSString *)infoHash {
    auto it = _handles.find(std::string(infoHash.UTF8String));
    return it != _handles.end() ? it->second : lt::torrent_handle();
}

- (void)writeResumeData:(lt::save_resume_data_alert const *)alert {
    std::vector<char> buffer = lt::write_resume_data_buf(alert->params);
    NSString *hash = hashString(alert->handle.info_hashes());
    NSString *path = [str(_resumeDir) stringByAppendingPathComponent:[hash stringByAppendingPathExtension:@"fastresume"]];
    [[NSData dataWithBytes:buffer.data() length:buffer.size()] writeToFile:path atomically:YES];
}

- (LTSessionSnapshot *)refresh {
    LTSessionSnapshot *snap = [LTSessionSnapshot new];
    snap.torrents = @[];
    if (!_session) return snap;

    std::vector<lt::alert *> alerts;
    _session->pop_alerts(&alerts);
    for (lt::alert *a : alerts) {
        if (auto *rd = lt::alert_cast<lt::save_resume_data_alert>(a)) {
            [self writeResumeData:rd];
        } else if (auto *tf = lt::alert_cast<lt::torrent_finished_alert>(a)) {
            if (tf->handle.is_valid()) tf->handle.save_resume_data(lt::torrent_handle::save_info_dict);
        } else if (auto *md = lt::alert_cast<lt::metadata_received_alert>(a)) {
            // Metadata for a magnet just arrived — apply any deferred content layout, then persist.
            if (md->handle.is_valid()) {
                std::string hash = std::string(hashString(md->handle.status().info_hashes).UTF8String);
                auto it = _pendingLayout.find(hash);
                if (it != _pendingLayout.end()) {
                    [self applyLayout:it->second toHandle:md->handle];
                    _pendingLayout.erase(it);
                }
                md->handle.save_resume_data(lt::torrent_handle::save_info_dict);
            }
        }
    }

    _handles.clear();
    NSMutableArray<LTTorrentInfo *> *out = [NSMutableArray array];

    for (lt::torrent_handle const &h : _session->get_torrents()) {
        if (!h.is_valid()) continue;
        lt::torrent_status st = h.status();
        NSString *hash = hashString(st.info_hashes);
        _handles[std::string(hash.UTF8String)] = h;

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

        std::shared_ptr<const lt::torrent_info> ti = h.torrent_file();
        int64_t totalSize = ti ? ti->total_size() : st.total_wanted;
        t.size = totalSize;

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
        t.downloadLimit = h.download_limit();
        t.uploadLimit = h.upload_limit();

        NSMutableArray<LTFileInfo *> *files = [NSMutableArray array];
        if (ti) {
            lt::file_storage const &fs = ti->files();
            std::vector<std::int64_t> progress;
            h.file_progress(progress);
            std::vector<lt::download_priority_t> prios = h.get_file_priorities();
            std::vector<int> pieceAvail;
            h.piece_availability(pieceAvail);
            for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
                int idx = static_cast<int>(i);
                LTFileInfo *f = [LTFileInfo new];
                f.path = str(fs.file_path(i));
                f.size = fs.file_size(i);
                std::int64_t done = idx < (int)progress.size() ? progress[idx] : 0;
                f.progress = f.size > 0 ? (double)done / (double)f.size : 0.0;
                f.priority = idx < (int)prios.size() ? static_cast<int>(prios[idx]) : 4;
                f.availability = fileAvailability(fs, i, pieceAvail, f.progress);
                [files addObject:f];
            }
        }
        t.files = files;

        NSMutableArray<LTTrackerInfo *> *trackers = [NSMutableArray array];
        for (lt::announce_entry const &ae : h.trackers()) {
            LTTrackerInfo *tr = [LTTrackerInfo new];
            tr.url = str(ae.url);
            tr.tier = ae.tier;
            tr.working = ae.verified;
            [trackers addObject:tr];
        }
        t.trackers = trackers;

        // Base the ETA on wanted bytes, so deselected (priority-0) files don't inflate it
        // and it agrees with the wanted-based progress bar (st.progress).
        int64_t remaining = st.total_wanted - st.total_wanted_done;
        t.etaSeconds = (st.download_payload_rate > 0 && remaining > 0)
            ? (int)(remaining / st.download_payload_rate) : -1;

        [out addObject:t];
    }
    snap.torrents = out;

    lt::session_status ss = _session->status();
    snap.dhtNodes = ss.dht_nodes;
    snap.downloadRate = ss.payload_download_rate;
    snap.uploadRate = ss.payload_upload_rate;
    snap.totalDownload = ss.total_payload_download;
    snap.totalUpload = ss.total_payload_upload;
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

// Content layout: rewrite file paths so the torrent's root folder is added or stripped.
// "Original" (0) leaves them untouched. Used for .torrent adds (metadata known up front).
- (void)applyLayout:(int)layout toParams:(lt::add_torrent_params &)params {
    if (layout == 0 || !params.ti) return;
    lt::file_storage const &fs = params.ti->files();
    std::string root = rootFolder(fs);
    std::string name = fs.name();
    for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
        std::string p = fs.file_path(i);
        if (layout == 2 && !root.empty())      params.renamed_files[i] = p.substr(root.size() + 1);
        // "Create subfolder" is a no-op for a single-file torrent (qBittorrent matches this),
        // otherwise it would nest the file inside a same-named folder (movie.mkv/movie.mkv).
        else if (layout == 1 && root.empty() && fs.num_files() > 1)  params.renamed_files[i] = name + "/" + p;
    }
}

// Same, for a magnet whose metadata only just arrived: rename the live files in place.
- (void)applyLayout:(int)layout toHandle:(lt::torrent_handle const &)h {
    if (layout == 0 || !h.is_valid()) return;
    std::shared_ptr<const lt::torrent_info> ti = h.torrent_file();
    if (!ti) return;
    lt::file_storage const &fs = ti->files();
    std::string root = rootFolder(fs);
    std::string name = fs.name();
    for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
        std::string p = fs.file_path(i);
        if (layout == 2 && !root.empty())      h.rename_file(i, p.substr(root.size() + 1));
        else if (layout == 1 && root.empty() && fs.num_files() > 1)  h.rename_file(i, name + "/" + p);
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
    if (isFile) {
        auto ti = std::make_shared<lt::torrent_info>(std::string(source.UTF8String), ec);
        if (ec) return info;
        lt::info_hash_t const &ih = ti->info_hashes();
        info.infoHash = hashString(ih);
        if (ih.has_v1()) { std::ostringstream o; o << ih.v1; info.infoHashV1 = str(o.str()); }
        if (ih.has_v2()) { std::ostringstream o; o << ih.v2; info.infoHashV2 = str(o.str()); }
        info.name = str(ti->name());
        info.comment = str(ti->comment());
        info.totalSize = ti->total_size();
        info.creationDate = (int64_t)ti->creation_date();
        info.hasMetadata = YES;
        for (lt::announce_entry const &ae : ti->trackers()) [trackers addObject:str(ae.url)];

        lt::file_storage const &fs = ti->files();
        NSMutableArray<LTFileInfo *> *files = [NSMutableArray array];
        for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
            LTFileInfo *f = [LTFileInfo new];
            f.path = str(fs.file_path(i));
            f.size = fs.file_size(i);
            f.progress = 0;
            f.priority = 4;
            f.availability = 0;
            [files addObject:f];
        }
        info.files = files;
    } else {
        lt::add_torrent_params p = lt::parse_magnet_uri(source.UTF8String, ec);
        if (ec) return info;
        info.infoHash = hashString(p.info_hashes);
        if (p.info_hashes.has_v1()) { std::ostringstream o; o << p.info_hashes.v1; info.infoHashV1 = str(o.str()); }
        if (p.info_hashes.has_v2()) { std::ostringstream o; o << p.info_hashes.v2; info.infoHashV2 = str(o.str()); }
        info.name = str(p.name);
        for (std::string const &u : p.trackers) [trackers addObject:str(u)];
    }
    info.trackers = trackers;
    info.valid = YES;
    return info;
}

- (void)addTrackers:(NSString *)infoHash urls:(NSArray<NSString *> *)urls {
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
}

- (NSArray<LTPeerInfo *> *)peersFor:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (!h.is_valid()) return @[];
    std::vector<lt::peer_info> peers;
    h.get_peer_info(peers);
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
    lt::torrent_handle h = [self handleFor:infoHash];
    if (!h.is_valid()) return NO;
    std::shared_ptr<const lt::torrent_info> ti = h.torrent_file();
    if (!ti) return NO;
    try {
        lt::create_torrent ct(*ti);
        lt::entry e = ct.generate();
        std::vector<char> buffer;
        lt::bencode(std::back_inserter(buffer), e);
        NSData *data = [NSData dataWithBytes:buffer.data() length:buffer.size()];
        return [data writeToFile:path atomically:YES];
    } catch (...) {
        return NO;
    }
}

- (void)setFirstLastPiecePriority:(NSString *)infoHash enabled:(BOOL)enabled {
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
}

- (void)addMagnet:(NSString *)uri options:(LTAddOptions *)options {
    if (!_session || uri.length == 0) return;
    lt::error_code ec;
    lt::add_torrent_params params = lt::parse_magnet_uri(uri.UTF8String, ec);
    if (ec) return;
    [self applyOptions:options to:params];
    // No file list yet for a magnet — defer the layout until metadata_received.
    if (options.contentLayout != 0) {
        _pendingLayout[std::string(hashString(params.info_hashes).UTF8String)] = options.contentLayout;
    }
    _session->async_add_torrent(std::move(params));
}

- (void)addTorrentFile:(NSString *)path options:(LTAddOptions *)options {
    if (!_session || path.length == 0) return;
    lt::error_code ec;
    auto ti = std::make_shared<lt::torrent_info>(std::string(path.UTF8String), ec);
    if (ec) return;
    lt::add_torrent_params params;
    params.ti = ti;
    [self applyOptions:options to:params];
    [self applyLayout:options.contentLayout toParams:params];
    _session->async_add_torrent(std::move(params));
}

- (void)pause:(NSString *)infoHash {
    // A real user stop: drop out of the auto-managed queue and pause, so the session
    // doesn't immediately re-activate it.
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) {
        h.unset_flags(lt::torrent_flags::auto_managed);
        h.pause();
    }
}

- (void)resume:(NSString *)infoHash {
    // Rejoin the queue: auto-managed + resume lets the session schedule it by the limits.
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) {
        h.set_flags(lt::torrent_flags::auto_managed);
        h.resume();
    }
}

- (void)queueTop:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) h.queue_position_top();
}

- (void)queueUp:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) h.queue_position_up();
}

- (void)queueDown:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) h.queue_position_down();
}

- (void)queueBottom:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) h.queue_position_bottom();
}

- (void)forceStart:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) {
        h.unset_flags(lt::torrent_flags::auto_managed);
        h.resume();
    }
}

- (void)forceRecheck:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) h.force_recheck();
}

- (void)forceReannounce:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) h.force_reannounce();
}

- (void)remove:(NSString *)infoHash deleteFiles:(BOOL)deleteFiles {
    if (!_session) return;
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) {
        NSString *path = [str(_resumeDir) stringByAppendingPathComponent:[infoHash stringByAppendingPathExtension:@"fastresume"]];
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        _session->remove_torrent(h, deleteFiles ? lt::session::delete_files : lt::remove_flags_t{});
    }
}

- (void)setLocation:(NSString *)infoHash path:(NSString *)path {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid() && path.length > 0) {
        [[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
        h.move_storage(std::string(path.UTF8String));
    }
}

- (void)setSequential:(NSString *)infoHash enabled:(BOOL)enabled {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (!h.is_valid()) return;
    if (enabled) h.set_flags(lt::torrent_flags::sequential_download);
    else h.unset_flags(lt::torrent_flags::sequential_download);
}

- (void)setFilePriority:(NSString *)infoHash fileIndex:(int)index priority:(int)priority {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) {
        h.file_priority(lt::file_index_t(index), lt::download_priority_t(static_cast<std::uint8_t>(priority)));
    }
}

- (void)renameFile:(NSString *)infoHash fileIndex:(int)index toPath:(NSString *)newPath {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid() && newPath.length > 0) {
        h.rename_file(lt::file_index_t(index), std::string(newPath.UTF8String));
    }
}

- (void)setDownloadLimit:(NSString *)infoHash bytesPerSecond:(int)limit {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) h.set_download_limit(limit);
}

- (void)setUploadLimit:(NSString *)infoHash bytesPerSecond:(int)limit {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (h.is_valid()) h.set_upload_limit(limit);
}

- (void)applySettings:(LTSessionConfig *)c {
    if (!_session) return;
    using sp_t = lt::settings_pack;
    lt::settings_pack sp;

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
}

- (NSString *)magnetLinkFor:(NSString *)infoHash {
    lt::torrent_handle h = [self handleFor:infoHash];
    if (!h.is_valid()) return nil;
    return str(lt::make_magnet_uri(h));
}

- (void)saveAllResumeData {
    if (!_session) return;
    for (lt::torrent_handle const &h : _session->get_torrents()) {
        if (h.is_valid() && h.in_session()) {
            h.save_resume_data(lt::torrent_handle::save_info_dict | lt::torrent_handle::only_if_modified);
        }
    }
}

@end
