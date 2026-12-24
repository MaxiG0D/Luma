//
//  LumaAV1Parser.h
//  Luma macOS
//

#ifndef LumaAV1Parser_h
#define LumaAV1Parser_h

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint32_t width;
    uint32_t height;
    uint8_t bit_depth;
    uint8_t color_primaries;
    uint8_t transfer_characteristics;
    uint8_t matrix_coefficients;
    uint8_t color_range;
    uint8_t chroma_sample_position;
    uint8_t subsampling_x;
    uint8_t subsampling_y;
    uint8_t mono_chrome;
    uint8_t seq_profile;
    uint8_t seq_level_idx_0;
    uint8_t seq_tier_0;
    uint8_t av1c[256];
    size_t av1c_len;
} LumaAV1SeqInfo;

/// Parses the first OBU_SEQUENCE_HEADER in an AV1 temporal unit (IDR frame)
/// and constructs the ISO-BMFF av1C codec configuration box payload.
bool LumaParseAV1SequenceHeader(const uint8_t *data, size_t len, LumaAV1SeqInfo *out);

#ifdef __cplusplus
}
#endif

#endif /* LumaAV1Parser_h */
