/* Exercise the real application callbacks without running a network server.
 * Keeping the coordinator private avoids introducing a production test API. */
#include <gst/gst.h>
#define main uxplay_application_main
#include "../uxplay.cpp"
#undef main

static void reset_test_state() {
    take_pending_video_request();
    remote_video_session = false;
    hls_prepare_pending = false;
    hls_prepare_deadline_us = 0;
    hls_to_rtp_requested = false;
    relaunch_video = false;
    g_atomic_int_set(&reset_loop, FALSE);
}

static void accept_play() {
    on_video_play(NULL, "file:///unused-test-media", 0.0f);
}

int main(int argc, char **argv) {
    gst_init(&argc, &argv);
    render_logger = logger_init();
    logger_set_callback(render_logger, log_callback, NULL);
    videoflip_t flip[2] = {NONE, NONE};
    video_renderer_init(render_logger, "HLS regression", flip, "", "", "",
                        "identity", "fakesink", "", "fakesink", false, false,
                        false, false, false, 3, "file:///unused-test-media");
    GMainLoop *loop = g_main_loop_new(NULL, FALSE);

    // Normal order: old mirror stops, then the URL arrives.
    reset_test_state();
    video_reset(NULL, RESET_TYPE_RTP_TO_HLS_TEARDOWN);
    g_assert_true(hls_prepare_pending.load());
    accept_play();
    hls_prepare_deadline_us = 0;
    reset_callback(loop);
    g_assert_false(hls_prepare_pending.load());
    g_assert_true(remote_video_session.load());
    g_assert_false(take_pending_video_request().url.empty());

    // Safari's observed order: /play arrives before mirror TEARDOWN.
    reset_test_state();
    accept_play();
    video_reset(NULL, RESET_TYPE_RTP_TO_HLS_TEARDOWN);
    g_assert_false(hls_prepare_pending.load());
    hls_prepare_deadline_us = 0;
    reset_callback(loop);
    g_assert_false(take_pending_video_request().url.empty());
    // Consuming the URL for renderer creation must not re-enable a deadline.
    video_reset(NULL, RESET_TYPE_RTP_TO_HLS_TEARDOWN);
    g_assert_false(hls_prepare_pending.load());
    reset_callback(loop);
    g_assert_false(pending_video_request_valid);

    // Repeated TEARDOWN cannot postpone a genuinely missing URL forever.
    reset_test_state();
    video_reset(NULL, RESET_TYPE_RTP_TO_HLS_TEARDOWN);
    hls_prepare_deadline_us = 0;
    video_reset(NULL, RESET_TYPE_RTP_TO_HLS_TEARDOWN);
    g_assert_cmpint(hls_prepare_deadline_us.load(), ==, 0);
    reset_callback(loop);
    g_assert_false(hls_prepare_pending.load());
    video_request_t timeout_request = take_pending_video_request();
    g_assert_true(timeout_request.preserve_connections);
    g_assert_true(timeout_request.url.empty());
    reset_callback(loop);
    g_assert_false(pending_video_request_valid);

    // A new /play after timeout supersedes its queued RTP fallback.
    reset_test_state();
    video_reset(NULL, RESET_TYPE_RTP_TO_HLS_TEARDOWN);
    hls_prepare_deadline_us = 0;
    reset_callback(loop);
    accept_play();
    reset_callback(loop);
    g_assert_true(remote_video_session.load());
    g_assert_false(take_pending_video_request().url.empty());

    // Cancellation removes the deadline; a later session can prepare again.
    reset_test_state();
    video_reset(NULL, RESET_TYPE_RTP_TO_HLS_TEARDOWN);
    video_reset(NULL, RESET_TYPE_HLS_TO_RTP);
    g_assert_false(hls_prepare_pending.load());
    take_pending_video_request();
    video_reset(NULL, RESET_TYPE_RTP_TO_HLS_TEARDOWN);
    g_assert_true(hls_prepare_pending.load());
    accept_play();
    g_assert_false(hls_prepare_pending.load());

    g_main_loop_unref(loop);
    video_renderer_destroy();
    logger_destroy(render_logger);
    return 0;
}
