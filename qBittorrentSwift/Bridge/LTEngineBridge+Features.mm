#import "LTEngineBridge+Private.h"

#include <libtorrent/peer_id.hpp>
#include <fstream>

namespace {

/// "1.2.3.4:6881" or "[::1]:6881".
bool parseEndpoint(std::string const &text, lt::tcp::endpoint &out) {
    std::size_t const colon = text.rfind(':');
    if (colon == std::string::npos || colon + 1 >= text.size()) return false;
    std::string host = text.substr(0, colon);
    if (host.size() > 2 && host.front() == '[' && host.back() == ']') host = host.substr(1, host.size() - 2);
    int const port = std::atoi(text.c_str() + colon + 1);
    lt::error_code ec;
    lt::address const address = lt::make_address(host, ec);
    if (ec || port <= 0 || port > 65535) return false;
    out = lt::tcp::endpoint(address, static_cast<std::uint16_t>(port));
    return true;
}

std::string trimmed(std::string const &s) {
    std::size_t const a = s.find_first_not_of(" \t\r"), b = s.find_last_not_of(" \t\r");
    return a == std::string::npos ? "" : s.substr(a, b - a + 1);
}

/// Lists write 001.002.003.004; a leading zero would be refused, or read as octal.
bool parseAddress(std::string text, lt::address &out) {
    text = trimmed(text);
    if (text.find(':') == std::string::npos) {
        std::string clean;
        for (std::size_t i = 0; i < text.size();) {
            while (text[i] == '0' && i + 1 < text.size() && std::isdigit((unsigned char)text[i + 1])) ++i;
            while (i < text.size() && text[i] != '.') clean += text[i++];
            if (i < text.size()) { clean += '.'; ++i; }
        }
        text = clean;
    }
    lt::error_code ec;
    out = lt::make_address(text, ec);
    return !ec;
}

bool addRange(lt::ip_filter &filter, std::string const &range) {
    std::size_t const dash = range.find('-');
    lt::address first, last;
    if (dash == std::string::npos || !parseAddress(range.substr(0, dash), first) || !parseAddress(range.substr(dash + 1), last)) return false;
    if (first.is_v4() != last.is_v4() || last < first) return false;
    filter.add_rule(first, last, lt::ip_filter::blocked);
    return true;
}

/// eMule's .dat ("1.2.3.4 - 1.2.3.9 , 100 , name") and PeerGuardian's text .p2p ("name:1.2.3.4-1.2.3.9").
long readTextList(std::istream &in, lt::ip_filter &filter) {
    long rules = 0;
    std::string line;
    while (std::getline(in, line)) {
        line = trimmed(line);
        if (line.empty() || line[0] == '#' || line.rfind("//", 0) == 0) continue;
        std::size_t const comma = line.find(',');
        std::string range = comma == std::string::npos ? line : line.substr(0, comma);
        if (range.find('-') != std::string::npos && addRange(filter, range)) {
            // In a .dat, a level above 127 means "allowed".
            if (comma != std::string::npos && std::atoi(line.c_str() + comma + 1) > 127) continue;
            ++rules;
            continue;
        }
        std::size_t const colon = line.rfind(':');
        if (colon != std::string::npos && addRange(filter, line.substr(colon + 1))) ++rules;
    }
    return rules;
}

/// PeerGuardian 2's binary list, versions 1 and 2: a name, then two addresses, over and over.
long readBinaryList(std::istream &in, lt::ip_filter &filter) {
    long rules = 0;
    std::string name;
    unsigned char raw[8];
    while (std::getline(in, name, '\0') && in.read(reinterpret_cast<char *>(raw), 8)) {
        auto const number = [&](int i) { return (std::uint32_t(raw[i]) << 24) | (raw[i + 1] << 16) | (raw[i + 2] << 8) | raw[i + 3]; };
        std::uint32_t const first = number(0), last = number(4);
        if (last < first) continue;
        filter.add_rule(lt::address_v4(first), lt::address_v4(last), lt::ip_filter::blocked);
        ++rules;
    }
    return rules;
}

}  // namespace

@implementation LTEngineBridge (Features)

- (void)setSessionPaused:(BOOL)paused {
    try {
        if (!_session) return;
        if (paused) _session->pause(); else _session->resume();
    } catch (...) { LTLogException(_cmd); }
}

- (void)setMaxConnections:(int)connections maxUploads:(int)uploads {
    try {
        if (!_session) return;
        for (lt::torrent_handle const &h : _session->get_torrents()) {
            h.set_max_connections(connections > 1 ? connections : -1);
            h.set_max_uploads(uploads > 0 ? uploads : -1);
        }
    } catch (...) { LTLogException(_cmd); }
}

- (void)setFlag:(lt::torrent_flags_t)flag of:(NSString *)infoHash to:(BOOL)on {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return;
        if (on) h.set_flags(flag); else h.unset_flags(flag);
        [self requestSave:h flags:lt::torrent_handle::save_info_dict];
    } catch (...) { LTLogException(_cmd); }
}

- (void)setSuperSeeding:(NSString *)infoHash enabled:(BOOL)enabled {
    [self setFlag:lt::torrent_flags::super_seeding of:infoHash to:enabled];
}

- (void)setDiscovery:(NSString *)infoHash dht:(BOOL)dht pex:(BOOL)pex lsd:(BOOL)lsd {
    [self setFlag:lt::torrent_flags::disable_dht of:infoHash to:!dht];
    [self setFlag:lt::torrent_flags::disable_pex of:infoHash to:!pex];
    [self setFlag:lt::torrent_flags::disable_lsd of:infoHash to:!lsd];
}

- (void)setTrackers:(NSString *)infoHash urls:(NSArray<NSString *> *)urls tiers:(NSArray<NSNumber *> *)tiers {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return;
        std::vector<lt::announce_entry> entries;
        for (NSUInteger i = 0; i < urls.count; ++i) {
            lt::announce_entry entry{std::string(urls[i].UTF8String)};
            entry.tier = static_cast<std::uint8_t>(i < tiers.count ? std::clamp(tiers[i].intValue, 0, 255) : 0);
            entries.push_back(entry);
        }
        h.replace_trackers(entries);
        h.force_reannounce();
        [self requestSave:h flags:lt::torrent_handle::save_info_dict];
    } catch (...) { LTLogException(_cmd); }
}

- (void)reannounce:(NSString *)infoHash trackers:(NSArray<NSString *> *)urls {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return;
        std::set<std::string> wanted;
        for (NSString *url in urls) wanted.insert(std::string(url.UTF8String));
        int index = 0;
        for (lt::announce_entry const &entry : h.trackers()) {
            if (wanted.count(entry.url)) h.force_reannounce(0, index, lt::torrent_handle::ignore_min_interval);
            ++index;
        }
        if (wanted.count("** [DHT] **")) h.force_dht_announce();
    } catch (...) { LTLogException(_cmd); }
}

- (void)addWebSeeds:(NSString *)infoHash urls:(NSArray<NSString *> *)urls {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return;
        for (NSString *url in urls) h.add_url_seed(std::string(url.UTF8String));
        [self requestSave:h flags:lt::torrent_handle::save_info_dict];
    } catch (...) { LTLogException(_cmd); }
}

- (void)removeWebSeeds:(NSString *)infoHash urls:(NSArray<NSString *> *)urls {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return;
        for (NSString *url in urls) h.remove_url_seed(std::string(url.UTF8String));
        [self requestSave:h flags:lt::torrent_handle::save_info_dict];
    } catch (...) { LTLogException(_cmd); }
}

- (NSInteger)addPeers:(NSString *)infoHash addresses:(NSArray<NSString *> *)addresses {
    NSInteger added = 0;
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        if (!h.is_valid()) return 0;
        for (NSString *text in addresses) {
            lt::tcp::endpoint endpoint;
            if (!parseEndpoint(trimmed(text.UTF8String), endpoint)) continue;
            h.connect_peer(endpoint);
            ++added;
        }
    } catch (...) { LTLogException(_cmd); }
    return added;
}

- (NSData *)torrentData:(NSString *)infoHash {
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        std::shared_ptr<const lt::torrent_info> ti = h.is_valid() ? h.torrent_file() : nullptr;
        if (!ti) return nil;
        lt::create_torrent ct(*ti);
        // The trackers as they are now, including the ones added or removed here.
        lt::entry e = ct.generate();
        lt::entry::list_type tiers;
        int tier = -1;
        for (lt::announce_entry const &entry : h.trackers()) {
            if (entry.tier != tier) { tiers.emplace_back(lt::entry::list_type()); tier = entry.tier; }
            tiers.back().list().emplace_back(entry.url);
        }
        e.dict().erase("announce");
        e.dict().erase("announce-list");
        if (!tiers.empty()) {
            e["announce"] = tiers.front().list().front().string();
            e["announce-list"] = tiers;
        }
        std::vector<char> buffer;
        lt::bencode(std::back_inserter(buffer), e);
        return [NSData dataWithBytes:buffer.data() length:buffer.size()];
    } catch (...) {
        LTLogException(_cmd);
        return nil;
    }
}

- (NSArray<LTFileInfo *> *)filesFor:(NSString *)infoHash {
    NSMutableArray<LTFileInfo *> *files = [NSMutableArray array];
    try {
        lt::torrent_handle h = [self handleFor:infoHash];
        std::shared_ptr<const lt::torrent_info> ti = h.is_valid() ? h.torrent_file() : nullptr;
        if (!ti) return files;
        std::vector<std::int64_t> progress;
        h.file_progress(progress);
        std::vector<lt::download_priority_t> const priorities = h.get_file_priorities();
        lt::file_storage const &fs = ti->files();
        for (lt::file_index_t i(0); i < fs.end_file(); ++i) {
            int const index = static_cast<int>(i);
            LTFileInfo *file = [LTFileInfo new];
            NSString *path = LTString(fs.file_path(i));
            NSString *suffix = LTString(kIncompleteSuffix);
            file.path = [path hasSuffix:suffix] ? [path substringToIndex:path.length - suffix.length] : path;
            file.size = fs.file_size(i);
            file.isPadding = fs.pad_file_at(i);
            file.progress = file.size > 0 && index < (int)progress.size() ? (double)progress[index] / (double)file.size : 0;
            file.priority = index < (int)priorities.size() ? static_cast<int>(priorities[index]) : 4;
            [files addObject:file];
        }
    } catch (...) { LTLogException(_cmd); }
    return files;
}

// MARK: Metadata for the Add dialog

- (void)startMetadataFetch:(NSString *)magnet {
    try {
        if (!_session) return;
        lt::error_code ec;
        lt::add_torrent_params params = lt::parse_magnet_uri(magnet.UTF8String, ec);
        if (ec) return;
        std::string const key(LTHashString(params.info_hashes).UTF8String);
        {
            std::lock_guard<std::mutex> guard(_stateLock);
            if (_handles.count(key) || _metadataFetches.count(key) || _fetchedMetadata.count(key)) return;
            _metadataFetches[key] = params;
        }
        params.save_path = std::string(NSTemporaryDirectory().UTF8String);
        params.flags &= ~(lt::torrent_flags::paused | lt::torrent_flags::auto_managed);
        params.flags |= lt::torrent_flags::upload_mode;   // never writes a file
        _session->async_add_torrent(std::move(params));
    } catch (...) { LTLogException(_cmd); }
}

- (NSString *)metadataFileFor:(NSString *)infoHash {
    std::lock_guard<std::mutex> guard(_stateLock);
    auto it = _fetchedMetadata.find(std::string(infoHash.UTF8String));
    return it == _fetchedMetadata.end() ? nil : LTString(it->second);
}

- (void)cancelMetadataFetch:(NSString *)infoHash {
    try {
        std::string const key(infoHash.UTF8String);
        lt::info_hash_t hashes;
        {
            std::lock_guard<std::mutex> guard(_stateLock);
            auto it = _metadataFetches.find(key);
            if (it == _metadataFetches.end()) return;
            hashes = it->second.info_hashes;
        }
        lt::torrent_handle h = _session->find_torrent(hashes.has_v1() ? hashes.v1 : hashes.get_best());
        if (h.is_valid()) _session->remove_torrent(h);
        std::lock_guard<std::mutex> guard(_stateLock);
        _metadataFetches.erase(key);
    } catch (...) { LTLogException(_cmd); }
}

// MARK: Blocked addresses

- (NSInteger)applyIPFilter:(NSString *)path banned:(NSArray<NSString *> *)addresses {
    try {
        if (!_session) return -1;
        lt::ip_filter filter;
        long rules = 0;
        if (path.length > 0) {
            std::ifstream in(path.fileSystemRepresentation, std::ios::binary);
            if (!in) return -1;
            char magic[8] = {};
            in.read(magic, 8);
            if (in.gcount() == 8 && std::string(magic, 7) == std::string("\xff\xff\xff\xffP2B", 7)) {
                if (magic[7] != 1 && magic[7] != 2) return -1;
                rules = readBinaryList(in, filter);
            } else {
                in.clear();
                in.seekg(0);
                rules = readTextList(in, filter);
            }
        }
        for (NSString *text in addresses) {
            lt::address address;
            if (parseAddress(text.UTF8String, address)) filter.add_rule(address, address, lt::ip_filter::blocked);
        }
        _session->set_ip_filter(filter);
        return rules;
    } catch (...) {
        LTLogException(_cmd);
        return -1;
    }
}

@end
