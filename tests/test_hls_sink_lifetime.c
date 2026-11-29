#include <gst/gst.h>
#include "../renderers/video_renderer.h"

static void test_log(void *cls, int level, const char *message) {
    g_printerr("%s\n", message);
}

int main(int argc, char **argv) {
    gst_init(&argc, &argv);
    logger_t *logger = logger_init();
    logger_set_callback(logger, test_log, NULL);
    videoflip_t flip[2] = {NONE, NONE};
    // Real playbin and parsed sink bins, without network, KMS or PCM access.
    // G_DEBUG=fatal-criticals turns stale sink references into a test failure.
    for (unsigned int version = 2; version <= 3; ++version) {
        for (int cycle = 0; cycle < 3; ++cycle) {
            video_renderer_init(logger, "HLS regression", flip, "", "", "",
                                "identity", "fakesink", "", "fakesink",
                                false, false, false, false, false, version,
                                "file:///unused-test-media");
            if (cycle % 2) video_renderer_stop();
            video_renderer_destroy();
        }
    }
    logger_destroy(logger);
    return 0;
}
