#ifndef CTAGLIB_BRIDGE_H
#define CTAGLIB_BRIDGE_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    char *mimeType;
    char *pictureType;
    char *description;
    uint8_t *data;
    size_t dataLength;
} TSArtworkData;

typedef struct {
    char *key;
    char *value;
} TSTagExtraPair;

typedef struct {
    char *title;
    char *artist;
    char *album;
    char *albumArtist;
    char *composer;
    char *genre;
    char *date;
    int32_t trackNumber;
    int32_t trackTotal;
    int32_t discNumber;
    int32_t discTotal;
    char *comment;
    char *lyrics;
    char *grouping;
    int32_t bpm;
    int32_t rating; /* 0-100 normalized, -1 if unset */
    char *isrc;
    int32_t isCompilation; /* -1 unset, 0 false, 1 true */
    char *copyright;
    char *encoder;
    char *musicBrainzTrackID;
    char *musicBrainzAlbumID;
    char *musicBrainzArtistID;
    char *musicBrainzReleaseGroupID;
    char *replayGainTrackGain;
    char *replayGainTrackPeak;
    char *replayGainAlbumGain;
    char *replayGainAlbumPeak;

    TSArtworkData *artworks;
    size_t artworkCount;

    TSTagExtraPair *extras;
    size_t extraCount;
} TSTagRecord;

typedef enum {
    TS_WAV_META_NONE = 0,
    TS_WAV_META_RIFF_INFO = 1,
    TS_WAV_META_ID3 = 2,
    TS_WAV_META_BOTH = 3
} TSWavMetadataMode;

typedef struct {
    int32_t id3v2Version; /* 3 or 4, default 4 */
    bool writeID3v1;      /* MP3 ID3v1 copy */
    TSWavMetadataMode wavMetadataMode;
    bool replaceArtworks; /* if true, replace embedded pictures with record->artworks */
} TSTagWriteOptions;

bool ts_tag_read(const char *path, TSTagRecord *outRecord, char **errorOut);
bool ts_tag_write(const char *path, const TSTagRecord *record, const TSTagWriteOptions *options, char **errorOut);
bool ts_tag_strip(const char *path, char **errorOut);
void ts_tag_free_record(TSTagRecord *record);
void ts_tag_free_string(char *str);

#ifdef __cplusplus
}
#endif

#endif /* CTAGLIB_BRIDGE_H */
