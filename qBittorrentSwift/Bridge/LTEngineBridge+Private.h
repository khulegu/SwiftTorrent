// Shared by the files that make up LTEngineBridge. C++ only: never import it from Swift.
#import "LTEngineBridge.h"

#include <libtorrent/session.hpp>
#include <libtorrent/session_params.hpp>
#include <libtorrent/extensions/ut_metadata.hpp>
#include <libtorrent/extensions/smart_ban.hpp>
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
#include <libtorrent/session_stats.hpp>
#include <libtorrent/info_hash.hpp>
#include <libtorrent/write_resume_data.hpp>
#include <libtorrent/read_resume_data.hpp>
#include <libtorrent/create_torrent.hpp>
#include <libtorrent/bencode.hpp>
#include <libtorrent/bdecode.hpp>
#include <libtorrent/storage_defs.hpp>
#include <libtorrent/span.hpp>
#include <libtorrent/version.hpp>

// Force the header-only Boost.Asio SSL error category into this TU; libtorrent (built
// with TORRENT_USE_OPENSSL) references it but doesn't export it from its dylib.
#include <boost/asio/ssl/error.hpp>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <exception>
#include <memory>
#include <mutex>
#include <string>
#include <sstream>
#include <set>
#include <map>
#include <unordered_map>
#include <vector>

/// Files that go to the Trash as soon as libtorrent has closed them.
struct LTLeavingFiles {
    lt::torrent_handle handle;
    NSString *name;
    NSString *folder;                   // the save path
    NSArray<NSString *> *paths;         // absolute
    NSDictionary<NSString *, NSString *> *renamed;    // those with a rename on its way: path → the new one
    std::chrono::steady_clock::time_point deadline;   // not later than this, closed or not
    bool closed = false;
};

/// A file list that was fetched for the Add dialog.
struct LTFetchedMetadata {
    std::string file;                   // the .torrent
    std::vector<char> info;             // its "info" part, as it came
};

/// The file names of a torrent, copied. libtorrent renames files on its own thread, in the very list
/// that `torrent_info` gives out, so nobody else can read the names there: they may just be freed.
struct LTFileNames {
    lt::torrent_handle handle;            // the same torrent can be removed and added again
    std::vector<std::string> paths;       // with every rename that was asked for, done or not
    std::map<int, int> renames;           // file → how many of its renames aren't answered yet
    std::string contentName;              // the torrent's own item in the save path, when there is just one
    bool isContentNameKnown = false;
    int fileCount = 0;                    // without the padding
    int answers = 0;                      // to renames, so far
    int doubts = 0;                       // a rename failed, or its answer got lost: read them again
};

@interface LTEngineBridge () {
    std::unique_ptr<lt::session> _session;
    std::unordered_map<std::string, lt::torrent_handle> _handles;
    std::unordered_map<std::string, int> _pendingLayout;   // magnet info-hash → layout, until metadata
    std::string _defaultSavePath;
    std::string _resumeDir;
    std::set<std::string> _removed;      // removed this run — late resume data for them is dropped
    std::vector<LTLeavingFiles> _leaving;   // guarded by _stateLock
    std::atomic<int> _pendingSaves;      // save_resume_data requests not yet answered by an alert

    // refresh runs on a background queue while every other method is called from the main
    // thread. _stateLock guards the containers above; _alertLock serializes pop_alerts +
    // processing, since each pop invalidates the alerts returned by the previous one.
    std::mutex _stateLock;
    std::mutex _alertLock;
    std::mutex _priorityLock;            // held while first and last pieces are set; never taken inside _stateLock
    std::mutex _trashLock;               // held while files go to the Trash; never taken inside _stateLock

    // A magnet with one hash may turn out to have the other one too. It keeps the key it was added
    // under: each of its hashes → that key. Guarded by _keyLock.
    std::mutex _keyLock;
    std::unordered_map<std::string, std::string> _keys;

    // Metadata fetched for the Add dialog: these torrents are never shown or saved.
    std::map<std::string, lt::add_torrent_params> _metadataFetches;   // info-hash → the magnet
    std::map<std::string, LTFetchedMetadata> _fetchedMetadata;        // by info-hash
    std::set<std::string> _restored;                                  // loaded at launch, so not "added" now
    std::unordered_map<std::string, LTFileNames> _fileNames;          // guarded by _stateLock
    std::set<std::string> _stopOnMetadata;                            // stop these once their file list is known
    std::set<std::string> _firstLast;                                 // first and last pieces come first; guarded by _stateLock
    std::set<std::string> _changedPriorities;                         // only touched while handling alerts

    std::atomic<bool> _appendIncompleteSuffix;
    NSMutableArray<LTEvent *> *_events;                               // since the last refresh
    std::map<std::string, std::int64_t> _counters;                    // from the last session_stats_alert
    std::string _sessionStatePath;
}
- (lt::torrent_handle)handleFor:(NSString *)infoHash;
/// What a torrent is known by everywhere above the bridge.
- (NSString *)keyOf:(lt::info_hash_t const &)hashes;
/// The same for one that may be new. `adding`: remembers the key.
- (NSString *)keyOfNew:(lt::info_hash_t const &)hashes adding:(BOOL)adding;
- (void)remember:(NSString *)key of:(lt::info_hash_t const &)hashes;
- (void)forgetKeyOf:(lt::info_hash_t const &)hashes;
- (std::string)writeFetched:(std::string const &)key info:(std::vector<char> const &)info magnet:(lt::add_torrent_params const &)magnet;
/// A copy of the torrent's file list, made on libtorrent's own thread between two renames.
/// nullptr without a file list.
- (std::shared_ptr<lt::torrent_info const>)copyOfInfo:(lt::torrent_handle const &)h;
- (NSArray<LTFileInfo *> *)filesOf:(lt::torrent_handle const &)h info:(lt::torrent_info const &)ti;
- (void)requestSave:(lt::torrent_handle const &)h flags:(lt::resume_data_flags_t)flags;
- (void)note:(LTEventKind)kind level:(LTLogLevel)level hash:(nullable NSString *)hash message:(NSString *)message;
- (void)applyOptions:(LTAddOptions *)options to:(lt::add_torrent_params &)params;
- (void)cancelMetadataFetch:(NSString *)infoHash;
@end

extern std::string const kIncompleteSuffix;
NSString *LTString(std::string const &s);
void LTLogException(SEL sel);
