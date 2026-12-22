#import "LTTorrentCreator.h"
#import "LTEngineBridge+Private.h"

@implementation LTCreateOptions @end

namespace {

lt::create_flags_t flagsFor(int format) {
    switch (format) {
        case 0: return lt::create_torrent::v1_only;
        case 2: return lt::create_torrent::v2_only;
        default: return {};
    }
}

lt::file_storage filesAt(NSString *path) {
    lt::file_storage fs;
    lt::add_files(fs, std::string(path.stringByStandardizingPath.UTF8String), [](std::string const &p) {
        // Finder's own files don't belong in anyone's download.
        return p.size() < 9 || p.compare(p.size() - 9, 9, ".DS_Store") != 0;
    });
    return fs;
}

NSError *failure(NSString *text) {
    return [NSError errorWithDomain:@"LTTorrentCreator" code:1 userInfo:@{NSLocalizedDescriptionKey: text}];
}

}  // namespace

@implementation LTTorrentCreator

+ (NSData *)createWithOptions:(LTCreateOptions *)o progress:(BOOL (^)(double))progress error:(NSError **)error {
    try {
        lt::file_storage fs = filesAt(o.sourcePath);
        if (fs.num_files() == 0 || fs.total_size() == 0) {
            if (error) *error = failure(@"There is nothing to share in it.");
            return nil;
        }
        lt::create_torrent ct(fs, o.pieceSize, flagsFor(o.format));
        int tier = 0;
        for (NSArray<NSString *> *urls in o.trackerTiers) {
            for (NSString *url in urls) ct.add_tracker(std::string(url.UTF8String), tier);
            ++tier;
        }
        for (NSString *url in o.webSeeds) ct.add_url_seed(std::string(url.UTF8String));
        if (o.comment.length > 0) ct.set_comment(o.comment.UTF8String);
        ct.set_creator("SwiftTorrent");
        ct.set_priv(o.isPrivate);

        struct Stopped {};
        int const count = ct.num_pieces();
        std::string const parent(o.sourcePath.stringByStandardizingPath.stringByDeletingLastPathComponent.UTF8String);
        lt::error_code ec;
        lt::set_piece_hashes(ct, parent, [&](lt::piece_index_t piece) {
            if (!progress((static_cast<int>(piece) + 1.0) / std::max(count, 1))) throw Stopped();
        }, ec);
        if (ec) {
            if (error) *error = failure(LTString(ec.message()));
            return nil;
        }
        lt::entry e = ct.generate();
        // Part of the info dictionary, so the same files get another hash on each tracker.
        if (o.source.length > 0) e["info"]["source"] = std::string(o.source.UTF8String);
        std::vector<char> buffer;
        lt::bencode(std::back_inserter(buffer), e);
        return [NSData dataWithBytes:buffer.data() length:buffer.size()];
    } catch (std::exception const &e) {
        if (error) *error = failure(LTString(e.what()));
        return nil;
    } catch (...) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil];
        return nil;
    }
}

+ (NSInteger)pieceCountFor:(NSString *)path pieceSize:(int)pieceSize format:(int)format {
    try {
        lt::file_storage fs = filesAt(path);
        if (fs.num_files() == 0) return 0;
        return lt::create_torrent(fs, pieceSize, flagsFor(format)).num_pieces();
    } catch (...) {
        return 0;
    }
}

@end
