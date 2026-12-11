// Ogg Vorbis 解码（krkr2 带的 libvorbisfile），NScripter 和 YU-RIS 共用。
// 原来在 PaperVNKiriKiri.mm 里；拆出来是为了 macOS 版能只编媒体部分（papervn_media）。
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vorbis/vorbisfile.h>
#include "papervn_kirikiri.h"

struct papervn_ogg {
    OggVorbis_File file;
    const uint8_t *data;
    size_t size;
    size_t position;
    int channels;
    double rate;
};

static size_t PaperVNOggRead(void *ptr, size_t size, size_t count, void *source) {
    auto *ogg = static_cast<papervn_ogg *>(source);
    size_t bytes = size * count;
    size_t available = ogg->size - ogg->position;
    if (bytes > available) bytes = available;
    if (bytes > 0) memcpy(ptr, ogg->data + ogg->position, bytes);
    ogg->position += bytes;
    return size > 0 ? bytes / size : 0;
}

static int PaperVNOggSeek(void *source, ogg_int64_t offset, int whence) {
    auto *ogg = static_cast<papervn_ogg *>(source);
    int64_t base = whence == SEEK_SET ? 0 : (whence == SEEK_CUR ? (int64_t)ogg->position : (int64_t)ogg->size);
    int64_t target = base + offset;
    if (target < 0 || target > (int64_t)ogg->size) return -1;
    ogg->position = (size_t)target;
    return 0;
}

static long PaperVNOggTell(void *source) {
    return (long)static_cast<papervn_ogg *>(source)->position;
}

papervn_ogg *papervn_ogg_open(const void *data, size_t size) {
    if (!data || size == 0) return nullptr;
    auto *ogg = new papervn_ogg();
    ogg->data = static_cast<const uint8_t *>(data);
    ogg->size = size;
    ogg->position = 0;
    ov_callbacks callbacks = {PaperVNOggRead, PaperVNOggSeek, nullptr, PaperVNOggTell};
    if (ov_open_callbacks(ogg, &ogg->file, nullptr, 0, callbacks) != 0) {
        delete ogg;
        return nullptr;
    }
    vorbis_info *info = ov_info(&ogg->file, -1);
    if (!info) {
        ov_clear(&ogg->file);
        delete ogg;
        return nullptr;
    }
    ogg->channels = info->channels;
    ogg->rate = (double)info->rate;
    return ogg;
}

int32_t papervn_ogg_channels(papervn_ogg *ogg) { return ogg ? ogg->channels : 0; }
double papervn_ogg_sample_rate(papervn_ogg *ogg) { return ogg ? ogg->rate : 0; }
int64_t papervn_ogg_total_frames(papervn_ogg *ogg) { return ogg ? (int64_t)ov_pcm_total(&ogg->file, -1) : 0; }

int64_t papervn_ogg_read(papervn_ogg *ogg, float *interleaved, int64_t frames) {
    if (!ogg || !interleaved) return 0;
    int64_t done = 0;
    int section = 0;
    while (done < frames) {
        float **channels = nullptr;
        long got = ov_read_float(&ogg->file, &channels, (int)(frames - done), &section);
        if (got == OV_HOLE) continue;
        if (got <= 0) break;
        for (long i = 0; i < got; i++) {
            for (int c = 0; c < ogg->channels; c++) {
                interleaved[(done + i) * ogg->channels + c] = channels[c][i];
            }
        }
        done += got;
    }
    return done;
}

void papervn_ogg_seek(papervn_ogg *ogg, int64_t frame) {
    if (ogg) ov_pcm_seek(&ogg->file, frame);
}

void papervn_ogg_close(papervn_ogg *ogg) {
    if (!ogg) return;
    ov_clear(&ogg->file);
    delete ogg;
}
