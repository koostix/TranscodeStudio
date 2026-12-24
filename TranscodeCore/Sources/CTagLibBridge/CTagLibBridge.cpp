#include "CTagLibBridge.h"

#include <taglib/fileref.h>
#include <taglib/tag.h>
#include <taglib/tpropertymap.h>
#include <taglib/tvariant.h>
#include <taglib/tbytevector.h>
#include <taglib/tstringlist.h>
#include <taglib/mpegfile.h>
#include <taglib/flacfile.h>
#include <taglib/mp4file.h>
#include <taglib/mp4tag.h>
#include <taglib/mp4item.h>
#include <taglib/wavfile.h>
#include <taglib/aifffile.h>
#include <taglib/vorbisfile.h>
#include <taglib/opusfile.h>
#include <taglib/infotag.h>
#include <taglib/id3v2tag.h>
#include <taglib/id3v2frame.h>
#include <taglib/textidentificationframe.h>
#include <taglib/unsynchronizedlyricsframe.h>
#include <taglib/popularimeterframe.h>
#include <taglib/commentsframe.h>

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

namespace {

char *dupCString(const std::string &s) {
    if (s.empty()) return nullptr;
    char *p = static_cast<char *>(std::malloc(s.size() + 1));
    if (!p) return nullptr;
    std::memcpy(p, s.c_str(), s.size() + 1);
    return p;
}

char *dupTagString(const TagLib::String &s) {
    if (s.isEmpty()) return nullptr;
    return dupCString(s.to8Bit(true));
}

std::string toLowerASCII(std::string s) {
    std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return s;
}

std::string getExtensionLower(const char *path) {
    std::string p(path ? path : "");
    auto pos = p.find_last_of('.');
    if (pos == std::string::npos) return "";
    return toLowerASCII(p.substr(pos + 1));
}

void parseSlashPair(const std::string &val, int32_t &numOut, int32_t &totalOut) {
    if (val.empty()) return;
    auto slash = val.find('/');
    try {
        if (slash == std::string::npos) {
            int n = std::stoi(val);
            if (n > 0) numOut = n;
        } else {
            std::string left = val.substr(0, slash);
            std::string right = val.substr(slash + 1);
            if (!left.empty()) {
                int n = std::stoi(left);
                if (n > 0) numOut = n;
            }
            if (!right.empty()) {
                int t = std::stoi(right);
                if (t > 0) totalOut = t;
            }
        }
    } catch (...) {}
}

std::string firstProp(const TagLib::PropertyMap &props, const char *key) {
    auto it = props.find(TagLib::String(key, TagLib::String::UTF8));
    if (it == props.end() || it->second.isEmpty()) return "";
    return it->second.front().to8Bit(true);
}

void setOrRemoveProp(TagLib::PropertyMap &props, const char *key, const char *value) {
    TagLib::String k(key, TagLib::String::UTF8);
    if (value && value[0] != '\0') {
        props.replace(k, TagLib::StringList(TagLib::String(value, TagLib::String::UTF8)));
    } else {
        props.erase(k);
    }
}

std::string formatSlashPair(int32_t number, int32_t total) {
    if (number <= 0 && total <= 0) return "";
    if (number > 0 && total > 0) return std::to_string(number) + "/" + std::to_string(total);
    if (number > 0) return std::to_string(number);
    return "";
}

void readID3v2Extras(TagLib::ID3v2::Tag *id3, TSTagRecord *rec) {
    if (!id3) return;

    if (!rec->lyrics) {
        auto frames = id3->frameListMap()["USLT"];
        if (!frames.isEmpty()) {
            if (auto *uslt = dynamic_cast<TagLib::ID3v2::UnsynchronizedLyricsFrame *>(frames.front())) {
                rec->lyrics = dupTagString(uslt->text());
            }
        }
    }
    if (!rec->grouping) {
        auto frames = id3->frameListMap()["TIT1"];
        if (!frames.isEmpty()) {
            rec->grouping = dupTagString(frames.front()->toString());
        }
    }
    if (rec->isCompilation == -1) {
        auto frames = id3->frameListMap()["TCMP"];
        if (!frames.isEmpty()) {
            std::string val = frames.front()->toString().to8Bit(true);
            rec->isCompilation = (val == "1" || toLowerASCII(val) == "true") ? 1 : 0;
        }
    }
    if (rec->rating == -1) {
        auto frames = id3->frameListMap()["POPM"];
        if (!frames.isEmpty()) {
            if (auto *popm = dynamic_cast<TagLib::ID3v2::PopularimeterFrame *>(frames.front())) {
                int r = popm->rating(); // 0-255
                rec->rating = (r * 100 + 127) / 255;
            }
        }
    }
    auto findTXXX = [&](const char *desc) -> std::string {
        if (auto *f = TagLib::ID3v2::UserTextIdentificationFrame::find(id3, TagLib::String(desc, TagLib::String::UTF8))) {
            auto list = f->fieldList();
            if (list.size() >= 2) return list[1].to8Bit(true);
        }
        return "";
    };
    if (!rec->replayGainTrackGain) {
        auto s = findTXXX("REPLAYGAIN_TRACK_GAIN");
        if (!s.empty()) rec->replayGainTrackGain = dupCString(s);
    }
    if (!rec->replayGainTrackPeak) {
        auto s = findTXXX("REPLAYGAIN_TRACK_PEAK");
        if (!s.empty()) rec->replayGainTrackPeak = dupCString(s);
    }
    if (!rec->replayGainAlbumGain) {
        auto s = findTXXX("REPLAYGAIN_ALBUM_GAIN");
        if (!s.empty()) rec->replayGainAlbumGain = dupCString(s);
    }
    if (!rec->replayGainAlbumPeak) {
        auto s = findTXXX("REPLAYGAIN_ALBUM_PEAK");
        if (!s.empty()) rec->replayGainAlbumPeak = dupCString(s);
    }
    if (!rec->albumArtist) {
        auto frames = id3->frameListMap()["TPE2"];
        if (!frames.isEmpty()) rec->albumArtist = dupTagString(frames.front()->toString());
    }
    if (!rec->composer) {
        auto frames = id3->frameListMap()["TCOM"];
        if (!frames.isEmpty()) rec->composer = dupTagString(frames.front()->toString());
    }
    if (!rec->isrc) {
        auto frames = id3->frameListMap()["TSRC"];
        if (!frames.isEmpty()) rec->isrc = dupTagString(frames.front()->toString());
    }
    if (!rec->copyright) {
        auto frames = id3->frameListMap()["TCOP"];
        if (!frames.isEmpty()) rec->copyright = dupTagString(frames.front()->toString());
    }
    if (!rec->encoder) {
        auto frames = id3->frameListMap()["TENC"];
        if (!frames.isEmpty()) rec->encoder = dupTagString(frames.front()->toString());
    }
}

void writeID3v2Extras(TagLib::ID3v2::Tag *id3, const TSTagRecord *rec) {
    if (!id3) return;

    // Lyrics (USLT)
    id3->removeFrames("USLT");
    if (rec->lyrics && rec->lyrics[0] != '\0') {
        auto *f = new TagLib::ID3v2::UnsynchronizedLyricsFrame(TagLib::String::UTF8);
        f->setLanguage("eng");
        f->setText(TagLib::String(rec->lyrics, TagLib::String::UTF8));
        id3->addFrame(f);
    }

    // Grouping (TIT1)
    id3->removeFrames("TIT1");
    if (rec->grouping && rec->grouping[0] != '\0') {
        auto *f = new TagLib::ID3v2::TextIdentificationFrame("TIT1", TagLib::String::UTF8);
        f->setText(TagLib::String(rec->grouping, TagLib::String::UTF8));
        id3->addFrame(f);
    }

    // Compilation (TCMP)
    id3->removeFrames("TCMP");
    if (rec->isCompilation == 1) {
        auto *f = new TagLib::ID3v2::TextIdentificationFrame("TCMP", TagLib::String::UTF8);
        f->setText("1");
        id3->addFrame(f);
    }

    // Rating (POPM)
    id3->removeFrames("POPM");
    if (rec->rating >= 0) {
        auto *f = new TagLib::ID3v2::PopularimeterFrame();
        f->setEmail("transcodestudio@local");
        int clamped = std::max(0, std::min(100, static_cast<int>(rec->rating)));
        f->setRating((clamped * 255 + 50) / 100);
        id3->addFrame(f);
    }

    auto setTXXX = [&](const char *desc, const char *val) {
        TagLib::String d(desc, TagLib::String::UTF8);
        while (auto *existing = TagLib::ID3v2::UserTextIdentificationFrame::find(id3, d)) {
            id3->removeFrame(existing);
        }
        if (val && val[0] != '\0') {
            auto *f = new TagLib::ID3v2::UserTextIdentificationFrame(d, TagLib::StringList(TagLib::String(val, TagLib::String::UTF8)), TagLib::String::UTF8);
            id3->addFrame(f);
        }
    };
    setTXXX("REPLAYGAIN_TRACK_GAIN", rec->replayGainTrackGain);
    setTXXX("REPLAYGAIN_TRACK_PEAK", rec->replayGainTrackPeak);
    setTXXX("REPLAYGAIN_ALBUM_GAIN", rec->replayGainAlbumGain);
    setTXXX("REPLAYGAIN_ALBUM_PEAK", rec->replayGainAlbumPeak);
}

void readRiffInfoIntoRecord(TagLib::RIFF::Info::Tag *info, TSTagRecord *rec) {
    if (!info) return;
    auto take = [&](char *&field, const char *fourcc) {
        if (field) return;
        TagLib::String v = info->fieldText(fourcc);
        if (!v.isEmpty()) field = dupTagString(v);
    };
    take(rec->title, "INAM");
    take(rec->artist, "IART");
    take(rec->album, "IPRD");
    take(rec->genre, "IGNR");
    take(rec->date, "ICRD");
    take(rec->comment, "ICMT");
    take(rec->copyright, "ICOP");
    take(rec->encoder, "ISFT");
    if (rec->trackNumber <= 0) {
        TagLib::String trk = info->fieldText("ITRK");
        if (!trk.isEmpty()) parseSlashPair(trk.to8Bit(true), rec->trackNumber, rec->trackTotal);
    }
}

void writeRecordToRiffInfo(TagLib::RIFF::Info::Tag *info, const TSTagRecord *rec) {
    if (!info) return;
    auto set = [&](const char *fourcc, const char *val) {
        if (val && val[0] != '\0') {
            info->setFieldText(fourcc, TagLib::String(val, TagLib::String::UTF8));
        } else {
            info->removeField(fourcc);
        }
    };
    set("INAM", rec->title);
    set("IART", rec->artist);
    set("IPRD", rec->album);
    set("IGNR", rec->genre);
    set("ICRD", rec->date);
    set("ICMT", rec->comment);
    set("ICOP", rec->copyright);
    set("ISFT", rec->encoder);
    if (rec->trackNumber > 0) {
        set("ITRK", std::to_string(rec->trackNumber).c_str());
    } else {
        info->removeField("ITRK");
    }
}

void populateCommonFromPropertyMap(const TagLib::PropertyMap &props, TSTagRecord *rec) {
    auto assignStr = [&](char *&target, const char *key) {
        if (target) return;
        std::string v = firstProp(props, key);
        if (!v.empty()) target = dupCString(v);
    };
    assignStr(rec->title, "TITLE");
    assignStr(rec->artist, "ARTIST");
    assignStr(rec->album, "ALBUM");
    assignStr(rec->albumArtist, "ALBUMARTIST");
    assignStr(rec->composer, "COMPOSER");
    assignStr(rec->genre, "GENRE");
    assignStr(rec->date, "DATE");
    assignStr(rec->comment, "COMMENT");
    assignStr(rec->lyrics, "LYRICS");
    assignStr(rec->grouping, "GROUPING");
    assignStr(rec->isrc, "ISRC");
    assignStr(rec->copyright, "COPYRIGHT");
    assignStr(rec->encoder, "ENCODEDBY");
    assignStr(rec->musicBrainzTrackID, "MUSICBRAINZ_TRACKID");
    assignStr(rec->musicBrainzAlbumID, "MUSICBRAINZ_ALBUMID");
    assignStr(rec->musicBrainzArtistID, "MUSICBRAINZ_ARTISTID");
    assignStr(rec->musicBrainzReleaseGroupID, "MUSICBRAINZ_RELEASEGROUPID");
    assignStr(rec->replayGainTrackGain, "REPLAYGAIN_TRACK_GAIN");
    assignStr(rec->replayGainTrackPeak, "REPLAYGAIN_TRACK_PEAK");
    assignStr(rec->replayGainAlbumGain, "REPLAYGAIN_ALBUM_GAIN");
    assignStr(rec->replayGainAlbumPeak, "REPLAYGAIN_ALBUM_PEAK");

    if (rec->trackNumber <= 0) {
        parseSlashPair(firstProp(props, "TRACKNUMBER"), rec->trackNumber, rec->trackTotal);
    }
    if (rec->trackTotal <= 0) {
        std::string tt = firstProp(props, "TRACKTOTAL");
        if (!tt.empty()) {
            try { rec->trackTotal = std::stoi(tt); } catch (...) {}
        }
    }
    if (rec->discNumber <= 0) {
        parseSlashPair(firstProp(props, "DISCNUMBER"), rec->discNumber, rec->discTotal);
    }
    if (rec->discTotal <= 0) {
        std::string dt = firstProp(props, "DISCTOTAL");
        if (!dt.empty()) {
            try { rec->discTotal = std::stoi(dt); } catch (...) {}
        }
    }
    if (rec->bpm <= 0) {
        std::string bpm = firstProp(props, "BPM");
        if (!bpm.empty()) {
            try { rec->bpm = std::stoi(bpm); } catch (...) {}
        }
    }
    if (rec->isCompilation == -1) {
        std::string comp = firstProp(props, "COMPILATION");
        if (!comp.empty()) {
            rec->isCompilation = (comp == "1" || toLowerASCII(comp) == "true") ? 1 : 0;
        }
    }
    if (rec->rating == -1) {
        std::string r = firstProp(props, "RATING");
        if (!r.empty()) {
            try { rec->rating = std::stoi(r); } catch (...) {}
        }
    }
}

TagLib::PropertyMap buildPropertyMapFromRecord(const TSTagRecord *rec, bool includeExtendedProps) {
    TagLib::PropertyMap props;
    setOrRemoveProp(props, "TITLE", rec->title);
    setOrRemoveProp(props, "ARTIST", rec->artist);
    setOrRemoveProp(props, "ALBUM", rec->album);
    setOrRemoveProp(props, "ALBUMARTIST", rec->albumArtist);
    setOrRemoveProp(props, "COMPOSER", rec->composer);
    setOrRemoveProp(props, "GENRE", rec->genre);
    setOrRemoveProp(props, "DATE", rec->date);
    setOrRemoveProp(props, "COMMENT", rec->comment);
    setOrRemoveProp(props, "ISRC", rec->isrc);
    setOrRemoveProp(props, "COPYRIGHT", rec->copyright);
    setOrRemoveProp(props, "ENCODEDBY", rec->encoder);
    setOrRemoveProp(props, "MUSICBRAINZ_TRACKID", rec->musicBrainzTrackID);
    setOrRemoveProp(props, "MUSICBRAINZ_ALBUMID", rec->musicBrainzAlbumID);
    setOrRemoveProp(props, "MUSICBRAINZ_ARTISTID", rec->musicBrainzArtistID);
    setOrRemoveProp(props, "MUSICBRAINZ_RELEASEGROUPID", rec->musicBrainzReleaseGroupID);

    std::string trk = formatSlashPair(rec->trackNumber, rec->trackTotal);
    if (!trk.empty()) setOrRemoveProp(props, "TRACKNUMBER", trk.c_str());
    std::string dsc = formatSlashPair(rec->discNumber, rec->discTotal);
    if (!dsc.empty()) setOrRemoveProp(props, "DISCNUMBER", dsc.c_str());
    if (rec->bpm > 0) {
        std::string b = std::to_string(rec->bpm);
        setOrRemoveProp(props, "BPM", b.c_str());
    }
    if (includeExtendedProps) {
        setOrRemoveProp(props, "LYRICS", rec->lyrics);
        setOrRemoveProp(props, "GROUPING", rec->grouping);
        if (rec->isCompilation == 1) setOrRemoveProp(props, "COMPILATION", "1");
        if (rec->rating >= 0) {
            std::string r = std::to_string(rec->rating);
            setOrRemoveProp(props, "RATING", r.c_str());
        }
        setOrRemoveProp(props, "REPLAYGAIN_TRACK_GAIN", rec->replayGainTrackGain);
        setOrRemoveProp(props, "REPLAYGAIN_TRACK_PEAK", rec->replayGainTrackPeak);
        setOrRemoveProp(props, "REPLAYGAIN_ALBUM_GAIN", rec->replayGainAlbumGain);
        setOrRemoveProp(props, "REPLAYGAIN_ALBUM_PEAK", rec->replayGainAlbumPeak);
        if (rec->trackTotal > 0) {
            std::string tt = std::to_string(rec->trackTotal);
            setOrRemoveProp(props, "TRACKTOTAL", tt.c_str());
        }
        if (rec->discTotal > 0) {
            std::string dt = std::to_string(rec->discTotal);
            setOrRemoveProp(props, "DISCTOTAL", dt.c_str());
        }
    }
    return props;
}

void readArtworksFromFile(TagLib::File *file, TSTagRecord *rec) {
    if (!file) return;
    auto pics = file->complexProperties("PICTURE");
    if (pics.isEmpty()) return;

    std::vector<TSArtworkData> out;
    for (const auto &vmap : pics) {
        auto dataIt = vmap.find("data");
        if (dataIt == vmap.end()) continue;
        TagLib::ByteVector bv = dataIt->second.value<TagLib::ByteVector>();
        if (bv.isEmpty()) continue;

        TSArtworkData art{};
        if (auto it = vmap.find("mimeType"); it != vmap.end()) {
            art.mimeType = dupTagString(it->second.value<TagLib::String>());
        }
        if (!art.mimeType) art.mimeType = dupCString("image/jpeg");
        if (auto it = vmap.find("pictureType"); it != vmap.end()) {
            art.pictureType = dupTagString(it->second.value<TagLib::String>());
        }
        if (!art.pictureType) art.pictureType = dupCString("Front Cover");
        if (auto it = vmap.find("description"); it != vmap.end()) {
            art.description = dupTagString(it->second.value<TagLib::String>());
        }
        art.dataLength = bv.size();
        art.data = static_cast<uint8_t *>(std::malloc(art.dataLength));
        if (art.data) {
            std::memcpy(art.data, bv.data(), art.dataLength);
            out.push_back(art);
        } else {
            std::free(art.mimeType);
            std::free(art.pictureType);
            std::free(art.description);
        }
    }

    if (!out.empty()) {
        rec->artworkCount = out.size();
        rec->artworks = static_cast<TSArtworkData *>(std::calloc(out.size(), sizeof(TSArtworkData)));
        for (size_t i = 0; i < out.size(); ++i) {
            rec->artworks[i] = out[i];
        }
    }
}

void writeArtworksToFile(TagLib::File *file, const TSTagRecord *rec) {
    if (!file) return;
    TagLib::List<TagLib::VariantMap> list;
    for (size_t i = 0; i < rec->artworkCount; ++i) {
        const auto &a = rec->artworks[i];
        if (!a.data || a.dataLength == 0) continue;
        TagLib::VariantMap m;
        m["data"] = TagLib::ByteVector(reinterpret_cast<const char *>(a.data), static_cast<unsigned int>(a.dataLength));
        m["mimeType"] = TagLib::String(a.mimeType ? a.mimeType : "image/jpeg", TagLib::String::UTF8);
        m["pictureType"] = TagLib::String(a.pictureType ? a.pictureType : "Front Cover", TagLib::String::UTF8);
        m["description"] = TagLib::String(a.description ? a.description : "", TagLib::String::UTF8);
        list.append(m);
    }
    file->setComplexProperties("PICTURE", list);
}

void initEmptyRecord(TSTagRecord *rec) {
    std::memset(rec, 0, sizeof(TSTagRecord));
    rec->trackNumber = 0;
    rec->trackTotal = 0;
    rec->discNumber = 0;
    rec->discTotal = 0;
    rec->bpm = 0;
    rec->rating = -1;
    rec->isCompilation = -1;
}

} // namespace

extern "C" {

bool ts_tag_read(const char *path, TSTagRecord *outRecord, char **errorOut) {
    if (!path || !outRecord) {
        if (errorOut) *errorOut = dupCString("Invalid arguments to ts_tag_read");
        return false;
    }
    initEmptyRecord(outRecord);

    std::string ext = getExtensionLower(path);

    if (ext == "mp3") {
        TagLib::MPEG::File f(path);
        if (!f.isValid()) {
            if (errorOut) *errorOut = dupCString("Failed to open MP3 file");
            return false;
        }
        populateCommonFromPropertyMap(f.properties(), outRecord);
        if (f.hasID3v2Tag()) readID3v2Extras(f.ID3v2Tag(false), outRecord);
        readArtworksFromFile(&f, outRecord);
        return true;
    } else if (ext == "wav" || ext == "wave") {
        TagLib::RIFF::WAV::File f(path);
        if (!f.isValid()) {
            if (errorOut) *errorOut = dupCString("Failed to open WAV file");
            return false;
        }
        if (f.hasID3v2Tag()) {
            populateCommonFromPropertyMap(f.properties(), outRecord);
            readID3v2Extras(f.ID3v2Tag(), outRecord);
        }
        if (f.hasInfoTag()) {
            readRiffInfoIntoRecord(f.InfoTag(), outRecord);
        }
        readArtworksFromFile(&f, outRecord);
        return true;
    } else if (ext == "aif" || ext == "aiff" || ext == "aifc") {
        TagLib::RIFF::AIFF::File f(path);
        if (!f.isValid()) {
            if (errorOut) *errorOut = dupCString("Failed to open AIFF file");
            return false;
        }
        if (f.hasID3v2Tag()) {
            populateCommonFromPropertyMap(f.properties(), outRecord);
            readID3v2Extras(f.tag(), outRecord);
        }
        readArtworksFromFile(&f, outRecord);
        return true;
    } else if (ext == "flac") {
        TagLib::FLAC::File f(path);
        if (!f.isValid()) {
            if (errorOut) *errorOut = dupCString("Failed to open FLAC file");
            return false;
        }
        populateCommonFromPropertyMap(f.properties(), outRecord);
        readArtworksFromFile(&f, outRecord);
        return true;
    } else if (ext == "m4a" || ext == "mp4" || ext == "m4b" || ext == "m4r" || ext == "m4v") {
        TagLib::MP4::File f(path);
        if (!f.isValid()) {
            if (errorOut) *errorOut = dupCString("Failed to open MP4 file");
            return false;
        }
        populateCommonFromPropertyMap(f.properties(), outRecord);
        if (auto *tag = f.tag()) {
            auto &items = tag->itemMap();
            if (!outRecord->lyrics && items.contains("\xA9lyr")) {
                outRecord->lyrics = dupTagString(items["\xA9lyr"].toStringList().toString("\n"));
            }
            if (!outRecord->grouping && items.contains("\xA9grp")) {
                outRecord->grouping = dupTagString(items["\xA9grp"].toStringList().toString(" "));
            }
            if (outRecord->isCompilation == -1 && items.contains("cpil")) {
                outRecord->isCompilation = items["cpil"].toBool() ? 1 : 0;
            }
            auto readFreeform = [&](char *&field, const char *key) {
                if (field) return;
                TagLib::String k(key, TagLib::String::UTF8);
                if (items.contains(k)) {
                    field = dupTagString(items[k].toStringList().toString(" "));
                }
            };
            readFreeform(outRecord->replayGainTrackGain, "----:com.apple.iTunes:replaygain_track_gain");
            readFreeform(outRecord->replayGainTrackPeak, "----:com.apple.iTunes:replaygain_track_peak");
            readFreeform(outRecord->replayGainAlbumGain, "----:com.apple.iTunes:replaygain_album_gain");
            readFreeform(outRecord->replayGainAlbumPeak, "----:com.apple.iTunes:replaygain_album_peak");
        }
        readArtworksFromFile(&f, outRecord);
        return true;
    }

    TagLib::FileRef ref(path);
    if (ref.isNull() || !ref.file() || !ref.file()->isValid()) {
        if (errorOut) *errorOut = dupCString("Unsupported or invalid file for TagLib");
        return false;
    }
    populateCommonFromPropertyMap(ref.file()->properties(), outRecord);
    readArtworksFromFile(ref.file(), outRecord);
    return true;
}

bool ts_tag_write(const char *path, const TSTagRecord *record, const TSTagWriteOptions *options, char **errorOut) {
    if (!path || !record) {
        if (errorOut) *errorOut = dupCString("Invalid arguments to ts_tag_write");
        return false;
    }
    TSTagWriteOptions opts{4, true, TS_WAV_META_BOTH, true};
    if (options) opts = *options;

    TagLib::ID3v2::Version id3ver = (opts.id3v2Version == 3) ? TagLib::ID3v2::v3 : TagLib::ID3v2::v4;
    std::string ext = getExtensionLower(path);

    if (ext == "mp3") {
        TagLib::MPEG::File f(path);
        if (!f.isValid()) {
            if (errorOut) *errorOut = dupCString("Failed to open MP3 file for writing");
            return false;
        }
        auto props = buildPropertyMapFromRecord(record, false);
        f.setProperties(props);
        if (auto *id3 = f.ID3v2Tag(true)) {
            writeID3v2Extras(id3, record);
        }
        if (opts.replaceArtworks) {
            writeArtworksToFile(&f, record);
        }
        int tags = TagLib::MPEG::File::ID3v2;
        if (opts.writeID3v1) tags |= TagLib::MPEG::File::ID3v1;
        auto dup = opts.writeID3v1 ? TagLib::MPEG::File::Duplicate : TagLib::MPEG::File::DoNotDuplicate;
        if (!f.save(tags, TagLib::MPEG::File::StripOthers, id3ver, dup)) {
            if (errorOut) *errorOut = dupCString("Failed to save MP3 tags");
            return false;
        }
        return true;
    } else if (ext == "wav" || ext == "wave") {
        TagLib::RIFF::WAV::File f(path);
        if (!f.isValid()) {
            if (errorOut) *errorOut = dupCString("Failed to open WAV file for writing");
            return false;
        }
        if (opts.wavMetadataMode == TS_WAV_META_NONE) {
            f.strip(TagLib::RIFF::WAV::File::AllTags);
            f.save();
            return true;
        }
        if (opts.wavMetadataMode == TS_WAV_META_ID3 || opts.wavMetadataMode == TS_WAV_META_BOTH) {
            auto props = buildPropertyMapFromRecord(record, false);
            f.setProperties(props);
            if (auto *id3 = f.ID3v2Tag()) {
                writeID3v2Extras(id3, record);
            }
            if (opts.replaceArtworks) {
                writeArtworksToFile(&f, record);
            }
        }
        if (opts.wavMetadataMode == TS_WAV_META_RIFF_INFO || opts.wavMetadataMode == TS_WAV_META_BOTH) {
            if (auto *info = f.InfoTag()) {
                writeRecordToRiffInfo(info, record);
            }
        }
        TagLib::RIFF::WAV::File::TagTypes saveTypes = TagLib::RIFF::WAV::File::AllTags;
        if (opts.wavMetadataMode == TS_WAV_META_RIFF_INFO) saveTypes = TagLib::RIFF::WAV::File::Info;
        else if (opts.wavMetadataMode == TS_WAV_META_ID3) saveTypes = TagLib::RIFF::WAV::File::ID3v2;
        if (!f.save(saveTypes, TagLib::RIFF::WAV::File::StripOthers, id3ver)) {
            if (errorOut) *errorOut = dupCString("Failed to save WAV tags");
            return false;
        }
        return true;
    } else if (ext == "aif" || ext == "aiff" || ext == "aifc") {
        TagLib::RIFF::AIFF::File f(path);
        if (!f.isValid()) {
            if (errorOut) *errorOut = dupCString("Failed to open AIFF file for writing");
            return false;
        }
        auto props = buildPropertyMapFromRecord(record, false);
        f.setProperties(props);
        if (auto *id3 = f.tag()) {
            writeID3v2Extras(id3, record);
        }
        if (opts.replaceArtworks) {
            writeArtworksToFile(&f, record);
        }
        if (!f.save(id3ver)) {
            if (errorOut) *errorOut = dupCString("Failed to save AIFF tags");
            return false;
        }
        return true;
    } else if (ext == "flac") {
        TagLib::FLAC::File f(path);
        if (!f.isValid()) {
            if (errorOut) *errorOut = dupCString("Failed to open FLAC file for writing");
            return false;
        }
        auto props = buildPropertyMapFromRecord(record, true);
        f.setProperties(props);
        if (opts.replaceArtworks) {
            writeArtworksToFile(&f, record);
        }
        if (!f.save()) {
            if (errorOut) *errorOut = dupCString("Failed to save FLAC tags");
            return false;
        }
        return true;
    } else if (ext == "m4a" || ext == "mp4" || ext == "m4b" || ext == "m4r" || ext == "m4v") {
        TagLib::MP4::File f(path);
        if (!f.isValid()) {
            if (errorOut) *errorOut = dupCString("Failed to open MP4 file for writing");
            return false;
        }
        auto props = buildPropertyMapFromRecord(record, true);
        f.setProperties(props);
        if (auto *tag = f.tag()) {
            if (record->lyrics && record->lyrics[0] != '\0') {
                tag->setItem("\xA9lyr", TagLib::MP4::Item(TagLib::StringList(TagLib::String(record->lyrics, TagLib::String::UTF8))));
            } else {
                tag->removeItem("\xA9lyr");
            }
            if (record->grouping && record->grouping[0] != '\0') {
                tag->setItem("\xA9grp", TagLib::MP4::Item(TagLib::StringList(TagLib::String(record->grouping, TagLib::String::UTF8))));
            } else {
                tag->removeItem("\xA9grp");
            }
            if (record->isCompilation == 1) {
                tag->setItem("cpil", TagLib::MP4::Item(true));
            } else {
                tag->removeItem("cpil");
            }
            auto setFreeform = [&](const char *key, const char *val) {
                TagLib::String k(key, TagLib::String::UTF8);
                if (val && val[0] != '\0') {
                    tag->setItem(k, TagLib::MP4::Item(TagLib::StringList(TagLib::String(val, TagLib::String::UTF8))));
                } else {
                    tag->removeItem(k);
                }
            };
            setFreeform("----:com.apple.iTunes:replaygain_track_gain", record->replayGainTrackGain);
            setFreeform("----:com.apple.iTunes:replaygain_track_peak", record->replayGainTrackPeak);
            setFreeform("----:com.apple.iTunes:replaygain_album_gain", record->replayGainAlbumGain);
            setFreeform("----:com.apple.iTunes:replaygain_album_peak", record->replayGainAlbumPeak);
        }
        if (opts.replaceArtworks) {
            writeArtworksToFile(&f, record);
        }
        if (!f.save()) {
            if (errorOut) *errorOut = dupCString("Failed to save MP4 tags");
            return false;
        }
        return true;
    }

    TagLib::FileRef ref(path);
    if (ref.isNull() || !ref.file() || !ref.file()->isValid()) {
        if (errorOut) *errorOut = dupCString("Unsupported or invalid file for writing tags");
        return false;
    }
    auto props = buildPropertyMapFromRecord(record, true);
    ref.file()->setProperties(props);
    if (opts.replaceArtworks) {
        writeArtworksToFile(ref.file(), record);
    }
    if (!ref.save()) {
        if (errorOut) *errorOut = dupCString("Failed to save tags");
        return false;
    }
    return true;
}

bool ts_tag_strip(const char *path, char **errorOut) {
    if (!path) {
        if (errorOut) *errorOut = dupCString("Invalid path");
        return false;
    }
    std::string ext = getExtensionLower(path);
    if (ext == "mp3") {
        TagLib::MPEG::File f(path);
        if (!f.isValid()) return false;
        return f.strip(TagLib::MPEG::File::AllTags);
    } else if (ext == "wav" || ext == "wave") {
        TagLib::RIFF::WAV::File f(path);
        if (!f.isValid()) return false;
        f.strip(TagLib::RIFF::WAV::File::AllTags);
        return f.save();
    } else if (ext == "flac") {
        TagLib::FLAC::File f(path);
        if (!f.isValid()) return false;
        f.strip(TagLib::FLAC::File::AllTags);
        return f.save();
    }
    TSTagRecord empty;
    initEmptyRecord(&empty);
    TSTagWriteOptions opts{4, false, TS_WAV_META_NONE, true};
    return ts_tag_write(path, &empty, &opts, errorOut);
}

void ts_tag_free_record(TSTagRecord *record) {
    if (!record) return;
    std::free(record->title);
    std::free(record->artist);
    std::free(record->album);
    std::free(record->albumArtist);
    std::free(record->composer);
    std::free(record->genre);
    std::free(record->date);
    std::free(record->comment);
    std::free(record->lyrics);
    std::free(record->grouping);
    std::free(record->isrc);
    std::free(record->copyright);
    std::free(record->encoder);
    std::free(record->musicBrainzTrackID);
    std::free(record->musicBrainzAlbumID);
    std::free(record->musicBrainzArtistID);
    std::free(record->musicBrainzReleaseGroupID);
    std::free(record->replayGainTrackGain);
    std::free(record->replayGainTrackPeak);
    std::free(record->replayGainAlbumGain);
    std::free(record->replayGainAlbumPeak);
    if (record->artworks) {
        for (size_t i = 0; i < record->artworkCount; ++i) {
            std::free(record->artworks[i].mimeType);
            std::free(record->artworks[i].pictureType);
            std::free(record->artworks[i].description);
            std::free(record->artworks[i].data);
        }
        std::free(record->artworks);
    }
    if (record->extras) {
        for (size_t i = 0; i < record->extraCount; ++i) {
            std::free(record->extras[i].key);
            std::free(record->extras[i].value);
        }
        std::free(record->extras);
    }
    initEmptyRecord(record);
}

void ts_tag_free_string(char *str) {
    std::free(str);
}

} // extern "C"
