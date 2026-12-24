//
//  LumaAV1Parser.c
//  Luma macOS
//
//  Minimal pure-C AV1 sequence header parser & av1C box builder (AV1 Spec §5.5.1–§5.5.2)
//  so macOS does not need to link static FFmpeg libraries for VideoToolbox AV1 decode.
//

#include "LumaAV1Parser.h"

#include <string.h>

typedef struct {
    const uint8_t *data;
    size_t size;
    size_t bit_pos;
    bool overflow;
} BitReader;

static uint32_t br_read_bits(BitReader *br, int count) {
    uint32_t val = 0;
    for (int i = 0; i < count; i++) {
        size_t byte_idx = br->bit_pos >> 3;
        if (byte_idx >= br->size) {
            br->overflow = true;
            return 0;
        }
        int shift = 7 - (int)(br->bit_pos & 7);
        uint32_t bit = (br->data[byte_idx] >> shift) & 1u;
        val = (val << 1) | bit;
        br->bit_pos++;
    }
    return val;
}

static uint32_t br_read_bit(BitReader *br) {
    return br_read_bits(br, 1);
}

static void br_skip_bits(BitReader *br, int count) {
    size_t total_bits = br->size * 8;
    if (br->bit_pos + (size_t)count > total_bits) {
        br->overflow = true;
        return;
    }
    br->bit_pos += (size_t)count;
}

static uint32_t br_read_uvlc(BitReader *br) {
    int leading_zeros = 0;
    while (!br->overflow) {
        uint32_t done = br_read_bit(br);
        if (done) {
            break;
        }
        leading_zeros++;
        if (leading_zeros >= 32) {
            return UINT32_MAX;
        }
    }
    if (leading_zeros == 0) {
        return 0;
    }
    uint32_t value = br_read_bits(br, leading_zeros);
    return value + ((1u << leading_zeros) - 1u);
}

static bool read_leb128(const uint8_t *data, size_t len, size_t *offset, uint64_t *value) {
    uint64_t result = 0;
    for (int i = 0; i < 8; i++) {
        if (*offset >= len) {
            return false;
        }
        uint8_t byte = data[(*offset)++];
        result |= ((uint64_t)(byte & 0x7Fu)) << (i * 7);
        if (!(byte & 0x80u)) {
            *value = result;
            return true;
        }
    }
    return false;
}

static size_t write_leb128(uint8_t *dst, size_t value) {
    size_t n = 0;
    do {
        uint8_t byte = (uint8_t)(value & 0x7Fu);
        value >>= 7;
        if (value != 0) {
            byte |= 0x80u;
        }
        dst[n++] = byte;
    } while (value != 0);
    return n;
}

static bool parse_timing_info(BitReader *br, uint8_t *equal_picture_interval) {
    br_skip_bits(br, 32); // num_units_in_display_tick
    br_skip_bits(br, 32); // time_scale
    *equal_picture_interval = (uint8_t)br_read_bit(br);
    if (*equal_picture_interval) {
        (void)br_read_uvlc(br); // num_ticks_per_picture_minus_1
    }
    return !br->overflow;
}

static bool parse_decoder_model_info(BitReader *br, uint8_t *buffer_delay_length_minus_1) {
    *buffer_delay_length_minus_1 = (uint8_t)br_read_bits(br, 5);
    br_skip_bits(br, 32); // num_units_in_decoding_tick
    br_skip_bits(br, 5);  // buffer_removal_time_length_minus_1
    br_skip_bits(br, 5);  // frame_presentation_time_length_minus_1
    return !br->overflow;
}

static bool parse_sequence_header_payload(const uint8_t *payload, size_t payload_len, LumaAV1SeqInfo *out) {
    BitReader br = { payload, payload_len, 0, false };

    uint8_t seq_profile = (uint8_t)br_read_bits(&br, 3);
    uint8_t still_picture = (uint8_t)br_read_bit(&br);
    uint8_t reduced_still_picture_header = (uint8_t)br_read_bit(&br);
    (void)still_picture;

    uint8_t timing_info_present_flag = 0;
    uint8_t decoder_model_info_present_flag = 0;
    uint8_t buffer_delay_length_minus_1 = 0;
    uint8_t initial_display_delay_present_flag = 0;
    uint8_t seq_level_idx_0 = 0;
    uint8_t seq_tier_0 = 0;

    if (reduced_still_picture_header) {
        seq_level_idx_0 = (uint8_t)br_read_bits(&br, 5);
    } else {
        timing_info_present_flag = (uint8_t)br_read_bit(&br);
        if (timing_info_present_flag) {
            uint8_t equal_picture_interval = 0;
            if (!parse_timing_info(&br, &equal_picture_interval)) {
                return false;
            }
            decoder_model_info_present_flag = (uint8_t)br_read_bit(&br);
            if (decoder_model_info_present_flag) {
                if (!parse_decoder_model_info(&br, &buffer_delay_length_minus_1)) {
                    return false;
                }
            }
        }

        initial_display_delay_present_flag = (uint8_t)br_read_bit(&br);
        uint32_t operating_points_cnt_minus_1 = br_read_bits(&br, 5);
        for (uint32_t i = 0; i <= operating_points_cnt_minus_1; i++) {
            br_skip_bits(&br, 12); // operating_point_idc[i]
            uint8_t level_idx = (uint8_t)br_read_bits(&br, 5);
            uint8_t tier = 0;
            if (level_idx > 7) {
                tier = (uint8_t)br_read_bit(&br);
            }
            if (i == 0) {
                seq_level_idx_0 = level_idx;
                seq_tier_0 = tier;
            }
            if (decoder_model_info_present_flag) {
                uint32_t decoder_model_present_for_this_op = br_read_bit(&br);
                if (decoder_model_present_for_this_op) {
                    int n = (int)buffer_delay_length_minus_1 + 1;
                    br_skip_bits(&br, n); // decoder_buffer_delay
                    br_skip_bits(&br, n); // encoder_buffer_delay
                    br_skip_bits(&br, 1); // low_delay_mode_flag
                }
            }
            if (initial_display_delay_present_flag) {
                uint32_t initial_display_delay_present_for_this_op = br_read_bit(&br);
                if (initial_display_delay_present_for_this_op) {
                    br_skip_bits(&br, 4); // initial_display_delay_minus_1
                }
            }
        }
    }

    int frame_width_bits_minus_1 = (int)br_read_bits(&br, 4);
    int frame_height_bits_minus_1 = (int)br_read_bits(&br, 4);
    uint32_t max_frame_width_minus_1 = br_read_bits(&br, frame_width_bits_minus_1 + 1);
    uint32_t max_frame_height_minus_1 = br_read_bits(&br, frame_height_bits_minus_1 + 1);

    uint32_t frame_id_numbers_present_flag = 0;
    if (!reduced_still_picture_header) {
        frame_id_numbers_present_flag = br_read_bit(&br);
    }
    if (frame_id_numbers_present_flag) {
        br_skip_bits(&br, 4); // delta_frame_id_length_minus_2
        br_skip_bits(&br, 3); // additional_frame_id_length_minus_1
    }

    br_skip_bits(&br, 1); // use_128x128_superblock
    br_skip_bits(&br, 1); // enable_filter_intra
    br_skip_bits(&br, 1); // enable_intra_edge_filter

    if (!reduced_still_picture_header) {
        br_skip_bits(&br, 1); // enable_interintra_compound
        br_skip_bits(&br, 1); // enable_masked_compound
        br_skip_bits(&br, 1); // enable_warped_motion
        br_skip_bits(&br, 1); // enable_dual_filter
        uint32_t enable_order_hint = br_read_bit(&br);
        if (enable_order_hint) {
            br_skip_bits(&br, 1); // enable_jnt_comp
            br_skip_bits(&br, 1); // enable_ref_frame_mvs
        }
        uint32_t seq_choose_screen_content_tools = br_read_bit(&br);
        uint32_t seq_force_screen_content_tools = seq_choose_screen_content_tools ? 2u : br_read_bit(&br);
        if (seq_force_screen_content_tools > 0) {
            uint32_t seq_choose_integer_mv = br_read_bit(&br);
            if (!seq_choose_integer_mv) {
                br_skip_bits(&br, 1); // seq_force_integer_mv
            }
        }
        if (enable_order_hint) {
            br_skip_bits(&br, 3); // order_hint_bits_minus_1
        }
    }

    br_skip_bits(&br, 1); // enable_superres
    br_skip_bits(&br, 1); // enable_cdef
    br_skip_bits(&br, 1); // enable_restoration

    // color_config() per AV1 Spec §5.5.2
    uint8_t high_bitdepth = (uint8_t)br_read_bit(&br);
    uint8_t twelve_bit = 0;
    uint8_t bit_depth = 8;
    if (seq_profile == 2 && high_bitdepth) {
        twelve_bit = (uint8_t)br_read_bit(&br);
        bit_depth = twelve_bit ? 12 : 10;
    } else if (seq_profile <= 2) {
        bit_depth = high_bitdepth ? 10 : 8;
    }

    uint8_t mono_chrome = 0;
    if (seq_profile != 1) {
        mono_chrome = (uint8_t)br_read_bit(&br);
    }

    uint8_t color_description_present_flag = (uint8_t)br_read_bit(&br);
    uint8_t color_primaries = 2;          // CP_UNSPECIFIED
    uint8_t transfer_characteristics = 2; // TC_UNSPECIFIED
    uint8_t matrix_coefficients = 2;      // MC_UNSPECIFIED
    if (color_description_present_flag) {
        color_primaries = (uint8_t)br_read_bits(&br, 8);
        transfer_characteristics = (uint8_t)br_read_bits(&br, 8);
        matrix_coefficients = (uint8_t)br_read_bits(&br, 8);
    }

    uint8_t color_range = 0;
    uint8_t subsampling_x = 1;
    uint8_t subsampling_y = 1;
    uint8_t chroma_sample_position = 0;

    if (mono_chrome) {
        color_range = (uint8_t)br_read_bit(&br);
        subsampling_x = 1;
        subsampling_y = 1;
        chroma_sample_position = 0;
    } else if (color_primaries == 1 && transfer_characteristics == 13 && matrix_coefficients == 0) {
        // sRGB identity matrix defaults
        color_range = 1;
        subsampling_x = 0;
        subsampling_y = 0;
    } else {
        color_range = (uint8_t)br_read_bit(&br);
        if (seq_profile == 0) {
            subsampling_x = 1;
            subsampling_y = 1;
        } else if (seq_profile == 1) {
            subsampling_x = 0;
            subsampling_y = 0;
        } else {
            if (bit_depth == 12) {
                subsampling_x = (uint8_t)br_read_bit(&br);
                if (subsampling_x) {
                    subsampling_y = (uint8_t)br_read_bit(&br);
                } else {
                    subsampling_y = 0;
                }
            } else {
                subsampling_x = 1;
                subsampling_y = 0;
            }
        }
        if (subsampling_x && subsampling_y) {
            chroma_sample_position = (uint8_t)br_read_bits(&br, 2);
        }
    }

    if (br.overflow) {
        return false;
    }

    out->width = max_frame_width_minus_1 + 1;
    out->height = max_frame_height_minus_1 + 1;
    out->bit_depth = bit_depth;
    out->color_primaries = color_primaries;
    out->transfer_characteristics = transfer_characteristics;
    out->matrix_coefficients = matrix_coefficients;
    out->color_range = color_range;
    out->chroma_sample_position = chroma_sample_position;
    out->subsampling_x = subsampling_x;
    out->subsampling_y = subsampling_y;
    out->mono_chrome = mono_chrome;
    out->seq_profile = seq_profile;
    out->seq_level_idx_0 = seq_level_idx_0;
    out->seq_tier_0 = seq_tier_0;

    // Build ISO-BMFF av1C config record (4-byte header + raw OBU_SEQUENCE_HEADER with size field)
    uint8_t high_bd_bit = (bit_depth > 8) ? 1u : 0u;
    uint8_t twelve_bit_flag = (bit_depth == 12) ? 1u : 0u;

    out->av1c[0] = 0x81u; // marker=1, version=1
    out->av1c[1] = (uint8_t)(((seq_profile & 0x07u) << 5) | (seq_level_idx_0 & 0x1Fu));
    out->av1c[2] = (uint8_t)(((seq_tier_0 & 0x01u) << 7) |
                             ((high_bd_bit & 0x01u) << 6) |
                             ((twelve_bit_flag & 0x01u) << 5) |
                             ((mono_chrome & 0x01u) << 4) |
                             ((subsampling_x & 0x01u) << 3) |
                             ((subsampling_y & 0x01u) << 2) |
                             (chroma_sample_position & 0x03u));
    out->av1c[3] = 0x00u; // initial_presentation_delay_present=0

    uint8_t leb[8];
    size_t leb_len = write_leb128(leb, payload_len);
    size_t total = 4 + 1 + leb_len + payload_len;
    if (total > sizeof(out->av1c)) {
        return false;
    }

    out->av1c[4] = 0x0Au; // obu_forbidden=0, obu_type=1 (SEQUENCE_HEADER), ext=0, has_size=1
    memcpy(&out->av1c[5], leb, leb_len);
    memcpy(&out->av1c[5 + leb_len], payload, payload_len);
    out->av1c_len = total;
    return true;
}

bool LumaParseAV1SequenceHeader(const uint8_t *data, size_t len, LumaAV1SeqInfo *out) {
    if (!data || len == 0 || !out) {
        return false;
    }
    memset(out, 0, sizeof(*out));

    size_t offset = 0;
    while (offset < len) {
        uint8_t header = data[offset++];
        if (header & 0x80u) {
            return false; // obu_forbidden_bit must be 0
        }
        uint8_t obu_type = (header >> 3) & 0x0Fu;
        bool has_ext = (header & 0x04u) != 0;
        bool has_size = (header & 0x02u) != 0;

        if (has_ext) {
            if (offset >= len) {
                return false;
            }
            offset++;
        }

        size_t payload_len = 0;
        if (has_size) {
            uint64_t sz = 0;
            if (!read_leb128(data, len, &offset, &sz) || sz > len - offset) {
                return false;
            }
            payload_len = (size_t)sz;
        } else {
            payload_len = len - offset;
        }

        if (obu_type == 1) { // OBU_SEQUENCE_HEADER
            return parse_sequence_header_payload(data + offset, payload_len, out);
        }

        offset += payload_len;
    }

    return false;
}
