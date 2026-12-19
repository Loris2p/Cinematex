#include "linux_mpv_player.h"

#include <epoxy/egl.h>
#include <epoxy/gl.h>
#include <gdk/gdkwayland.h>
#include <gdk/gdkx.h>
#include <mpv/client.h>
#include <mpv/render.h>
#include <mpv/render_gl.h>

#include <atomic>
#include <clocale>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

namespace {

using PfnEglCreateImageKhr = EGLImageKHR (*)(EGLDisplay dpy,
                                             EGLContext ctx,
                                             EGLenum target,
                                             EGLClientBuffer buffer,
                                             const EGLint* attrib_list);
using PfnEglDestroyImageKhr = EGLBoolean (*)(EGLDisplay dpy,
                                             EGLImageKHR image);
using PfnGlEglImageTargetTexture2DOes = void (*)(GLenum target,
                                                 GLeglImageOES image);

PfnEglCreateImageKhr g_egl_create_image_khr = nullptr;
PfnEglDestroyImageKhr g_egl_destroy_image_khr = nullptr;
PfnGlEglImageTargetTexture2DOes g_gl_egl_image_target_texture_2d_oes = nullptr;

bool EnsureEglImageExtensions() {
  static bool initialized = false;
  if (!initialized) {
    g_egl_create_image_khr = reinterpret_cast<PfnEglCreateImageKhr>(
        eglGetProcAddress("eglCreateImageKHR"));
    g_egl_destroy_image_khr = reinterpret_cast<PfnEglDestroyImageKhr>(
        eglGetProcAddress("eglDestroyImageKHR"));
    g_gl_egl_image_target_texture_2d_oes =
        reinterpret_cast<PfnGlEglImageTargetTexture2DOes>(
            eglGetProcAddress("glEGLImageTargetTexture2DOES"));
    initialized = true;
  }
  return g_egl_create_image_khr != nullptr &&
         g_egl_destroy_image_khr != nullptr &&
         g_gl_egl_image_target_texture_2d_oes != nullptr;
}

void* GetMpvGlProcAddress(void* /*ctx*/, const char* name) {
  return reinterpret_cast<void*>(eglGetProcAddress(name));
}

struct TrackItem {
  std::string id;
  std::string title;
  std::string lang;
};

struct StateDispatchPayload {
  FlMethodChannel* channel;
  int64_t texture_id;
  double position_sec;
  double duration_sec;
  bool playing;
  bool buffering;
  bool completed;
  double volume;
};

gboolean DispatchStateOnMainThread(gpointer user_data) {
  auto* p = static_cast<StateDispatchPayload*>(user_data);
  if (p->channel != nullptr) {
    g_autoptr(FlValue) args = fl_value_new_map();
    fl_value_set_string_take(args, "textureId", fl_value_new_int(p->texture_id));
    fl_value_set_string_take(
        args, "positionMs",
        fl_value_new_int(static_cast<int64_t>(p->position_sec * 1000.0)));
    fl_value_set_string_take(
        args, "durationMs",
        fl_value_new_int(static_cast<int64_t>(p->duration_sec * 1000.0)));
    fl_value_set_string_take(args, "playing", fl_value_new_bool(p->playing));
    fl_value_set_string_take(args, "buffering",
                             fl_value_new_bool(p->buffering));
    fl_value_set_string_take(args, "completed",
                             fl_value_new_bool(p->completed));
    fl_value_set_string_take(args, "volume", fl_value_new_float(p->volume));
    fl_method_channel_invoke_method(p->channel, "onState", args, nullptr,
                                    nullptr, nullptr);
    g_object_unref(p->channel);
  }
  delete p;
  return G_SOURCE_REMOVE;
}

struct TracksDispatchPayload {
  FlMethodChannel* channel;
  int64_t texture_id;
  std::vector<TrackItem> audio;
  std::vector<TrackItem> subtitles;
  std::string selected_audio;
  std::string selected_subtitle;
};

FlValue* BuildTrackListValue(const std::vector<TrackItem>& items) {
  FlValue* list = fl_value_new_list();
  for (const auto& item : items) {
    FlValue* map = fl_value_new_map();
    fl_value_set_string_take(map, "id", fl_value_new_string(item.id.c_str()));
    if (!item.title.empty()) {
      fl_value_set_string_take(map, "title",
                               fl_value_new_string(item.title.c_str()));
    }
    if (!item.lang.empty()) {
      fl_value_set_string_take(map, "language",
                               fl_value_new_string(item.lang.c_str()));
    }
    fl_value_append_take(list, map);
  }
  return list;
}

gboolean DispatchTracksOnMainThread(gpointer user_data) {
  auto* p = static_cast<TracksDispatchPayload*>(user_data);
  if (p->channel != nullptr) {
    g_autoptr(FlValue) args = fl_value_new_map();
    fl_value_set_string_take(args, "textureId", fl_value_new_int(p->texture_id));
    fl_value_set_string_take(args, "audioTracks",
                             BuildTrackListValue(p->audio));
    fl_value_set_string_take(args, "subtitleTracks",
                             BuildTrackListValue(p->subtitles));
    fl_value_set_string_take(
        args, "selectedAudioId",
        fl_value_new_string(p->selected_audio.c_str()));
    fl_value_set_string_take(
        args, "selectedSubtitleId",
        fl_value_new_string(p->selected_subtitle.c_str()));
    fl_method_channel_invoke_method(p->channel, "onTracks", args, nullptr,
                                    nullptr, nullptr);
    g_object_unref(p->channel);
  }
  delete p;
  return G_SOURCE_REMOVE;
}

struct ErrorDispatchPayload {
  FlMethodChannel* channel;
  int64_t texture_id;
  std::string message;
};

gboolean DispatchErrorOnMainThread(gpointer user_data) {
  auto* p = static_cast<ErrorDispatchPayload*>(user_data);
  if (p->channel != nullptr) {
    g_autoptr(FlValue) args = fl_value_new_map();
    fl_value_set_string_take(args, "textureId", fl_value_new_int(p->texture_id));
    fl_value_set_string_take(args, "message",
                             fl_value_new_string(p->message.c_str()));
    fl_method_channel_invoke_method(p->channel, "onError", args, nullptr,
                                    nullptr, nullptr);
    g_object_unref(p->channel);
  }
  delete p;
  return G_SOURCE_REMOVE;
}

struct ResizeDispatchPayload {
  FlMethodChannel* channel;
  int64_t texture_id;
  int32_t width;
  int32_t height;
};

gboolean DispatchResizeOnMainThread(gpointer user_data) {
  auto* p = static_cast<ResizeDispatchPayload*>(user_data);
  if (p->channel != nullptr) {
    g_autoptr(FlValue) args = fl_value_new_map();
    fl_value_set_string_take(args, "textureId", fl_value_new_int(p->texture_id));
    fl_value_set_string_take(args, "width", fl_value_new_int(p->width));
    fl_value_set_string_take(args, "height", fl_value_new_int(p->height));
    fl_method_channel_invoke_method(p->channel, "onResize", args, nullptr,
                                    nullptr, nullptr);
    g_object_unref(p->channel);
  }
  delete p;
  return G_SOURCE_REMOVE;
}

}  // namespace

G_DECLARE_FINAL_TYPE(CinematexLinuxMpvPlayer,
                     cinematex_linux_mpv_player,
                     CINEMATEX,
                     LINUX_MPV_PLAYER,
                     FlTextureGL)

struct _CinematexLinuxMpvPlayer {
  FlTextureGL parent_instance;

  GMutex lock;
  std::atomic<bool> destroyed;

  FlTextureRegistrar* texture_registrar;
  FlMethodChannel* channel;
  int64_t texture_id;

  mpv_handle* mpv;
  mpv_render_context* render_context;
  std::thread event_thread;
  bool event_thread_started;

  void* wl_display;
  void* x11_display;

  EGLDisplay egl_display;
  EGLContext egl_context;
  EGLSurface egl_surface;
  bool init_attempted;
  bool hw_initialized;

  // Pending open request deferred until mpv_render_context_create succeeds.
  std::string pending_uri;
  int64_t pending_start_sec;
  int64_t pending_seek_sec;

  // Cached playback state for event coalescing.
  double position_sec;
  double duration_sec;
  bool paused;
  bool buffering;
  bool completed;
  double volume;
  std::string selected_audio;
  std::string selected_subtitle;

  GLuint flutter_texture;
  GLuint fbo;
  GLuint mpv_texture;
  EGLImageKHR egl_image;

  int32_t current_width;
  int32_t current_height;
  bool logged_first_render;
};

G_DEFINE_TYPE(CinematexLinuxMpvPlayer,
              cinematex_linux_mpv_player,
              fl_texture_gl_get_type())

static void MpvRenderUpdateCallback(void* data) {
  auto* self = static_cast<CinematexLinuxMpvPlayer*>(data);
  if (self->destroyed.load(std::memory_order_acquire)) {
    return;
  }
  fl_texture_registrar_mark_texture_frame_available(self->texture_registrar,
                                                    FL_TEXTURE(self));
}

static void StartLoadFileLocked(CinematexLinuxMpvPlayer* self,
                                const std::string& uri,
                                int64_t start_sec) {
  if (self->mpv == nullptr || uri.empty()) return;
  self->pending_seek_sec = start_sec > 0 ? start_sec : 0;
  self->position_sec = 0.0;
  self->duration_sec = 0.0;
  self->completed = false;
  self->buffering = true;

  const char* cmd[] = {"loadfile", uri.c_str(), "replace", nullptr};
  mpv_command_async(self->mpv, 0, cmd);
  int pause_flag = 0;
  mpv_set_property_async(self->mpv, 0, "pause", MPV_FORMAT_FLAG, &pause_flag);
}

static void EmitStateLocked(CinematexLinuxMpvPlayer* self) {
  if (self->destroyed.load(std::memory_order_acquire) ||
      self->channel == nullptr) {
    return;
  }
  auto* p = new StateDispatchPayload{
      FL_METHOD_CHANNEL(g_object_ref(self->channel)),
      self->texture_id,
      self->position_sec,
      self->duration_sec,
      !self->paused && !self->completed && self->duration_sec > 0.0,
      self->buffering,
      self->completed,
      self->volume,
  };
  g_idle_add(DispatchStateOnMainThread, p);
}

static void EmitTracks(CinematexLinuxMpvPlayer* self) {
  if (self->destroyed.load(std::memory_order_acquire) || self->mpv == nullptr ||
      self->channel == nullptr) {
    return;
  }

  std::vector<TrackItem> audio;
  std::vector<TrackItem> subs;

  mpv_node list;
  if (mpv_get_property(self->mpv, "track-list", MPV_FORMAT_NODE, &list) >= 0) {
    if (list.format == MPV_FORMAT_NODE_ARRAY && list.u.list != nullptr) {
      for (int i = 0; i < list.u.list->num; ++i) {
        const mpv_node& entry = list.u.list->values[i];
        if (entry.format != MPV_FORMAT_NODE_MAP || entry.u.list == nullptr) {
          continue;
        }
        std::string type;
        std::string id;
        std::string title;
        std::string lang;
        for (int j = 0; j < entry.u.list->num; ++j) {
          const char* k = entry.u.list->keys[j];
          const mpv_node& v = entry.u.list->values[j];
          if (std::strcmp(k, "type") == 0 && v.format == MPV_FORMAT_STRING) {
            type = v.u.string;
          } else if (std::strcmp(k, "id") == 0 &&
                     v.format == MPV_FORMAT_INT64) {
            id = std::to_string(v.u.int64);
          } else if (std::strcmp(k, "title") == 0 &&
                     v.format == MPV_FORMAT_STRING) {
            title = v.u.string;
          } else if (std::strcmp(k, "lang") == 0 &&
                     v.format == MPV_FORMAT_STRING) {
            lang = v.u.string;
          }
        }
        if (id.empty()) continue;
        if (type == "audio") {
          audio.push_back(TrackItem{id, title, lang});
        } else if (type == "sub") {
          subs.push_back(TrackItem{id, title, lang});
        }
      }
    }
    mpv_free_node_contents(&list);
  }

  g_mutex_lock(&self->lock);
  const std::string sel_audio = self->selected_audio;
  const std::string sel_sub = self->selected_subtitle;
  g_mutex_unlock(&self->lock);

  auto* p = new TracksDispatchPayload{
      FL_METHOD_CHANNEL(g_object_ref(self->channel)),
      self->texture_id,
      std::move(audio),
      std::move(subs),
      sel_audio,
      sel_sub,
  };
  g_idle_add(DispatchTracksOnMainThread, p);
}

static void EmitError(CinematexLinuxMpvPlayer* self, const std::string& msg) {
  if (self->destroyed.load(std::memory_order_acquire) ||
      self->channel == nullptr || msg.empty()) {
    return;
  }
  auto* p = new ErrorDispatchPayload{
      FL_METHOD_CHANNEL(g_object_ref(self->channel)),
      self->texture_id,
      msg,
  };
  g_idle_add(DispatchErrorOnMainThread, p);
}

static void EventLoop(CinematexLinuxMpvPlayer* self) {
  while (!self->destroyed.load(std::memory_order_acquire)) {
    mpv_event* ev = mpv_wait_event(self->mpv, 0.25);
    if (ev == nullptr || ev->event_id == MPV_EVENT_NONE) {
      continue;
    }
    if (ev->event_id == MPV_EVENT_SHUTDOWN) {
      break;
    }

    if (ev->event_id == MPV_EVENT_LOG_MESSAGE) {
      auto* msg = static_cast<mpv_event_log_message*>(ev->data);
      if (msg != nullptr && msg->text != nullptr) {
        std::string text(msg->text);
        while (!text.empty() &&
               (text.back() == '\n' || text.back() == '\r')) {
          text.pop_back();
        }
        if (msg->log_level <= MPV_LOG_LEVEL_ERROR && !text.empty()) {
          g_printerr("[linux-mpv %s/%s] %s\n", msg->level, msg->prefix,
                     text.c_str());
          if (std::strcmp(msg->prefix, "cplayer") == 0 ||
              std::strcmp(msg->prefix, "stream") == 0) {
            EmitError(self, text);
          }
        }
      }
    } else if (ev->event_id == MPV_EVENT_END_FILE) {
      auto* ef = static_cast<mpv_event_end_file*>(ev->data);
      if (ef != nullptr && ef->reason == MPV_END_FILE_REASON_ERROR) {
        const char* err_str = mpv_error_string(ef->error);
        EmitError(self, err_str != nullptr ? err_str : "Playback failed");
      } else if (ef != nullptr && ef->reason == MPV_END_FILE_REASON_EOF) {
        g_mutex_lock(&self->lock);
        self->completed = true;
        self->buffering = false;
        EmitStateLocked(self);
        g_mutex_unlock(&self->lock);
      }
    } else if (ev->event_id == MPV_EVENT_FILE_LOADED) {
      g_mutex_lock(&self->lock);
      self->buffering = false;
      const int64_t seek_sec = self->pending_seek_sec;
      self->pending_seek_sec = 0;
      g_mutex_unlock(&self->lock);

      if (seek_sec > 0) {
        double target = static_cast<double>(seek_sec);
        mpv_set_property_async(self->mpv, 0, "time-pos", MPV_FORMAT_DOUBLE,
                               &target);
      }
      EmitTracks(self);
    } else if (ev->event_id == MPV_EVENT_PROPERTY_CHANGE) {
      auto* prop = static_cast<mpv_event_property*>(ev->data);
      if (prop == nullptr || prop->name == nullptr) continue;

      bool state_changed = false;
      bool tracks_changed = false;

      g_mutex_lock(&self->lock);
      if (std::strcmp(prop->name, "time-pos") == 0 &&
          prop->format == MPV_FORMAT_DOUBLE) {
        const double v = *static_cast<double*>(prop->data);
        if (std::isfinite(v) && v >= 0.0) {
          self->position_sec = v;
          state_changed = true;
        }
      } else if (std::strcmp(prop->name, "duration") == 0 &&
                 prop->format == MPV_FORMAT_DOUBLE) {
        const double v = *static_cast<double*>(prop->data);
        if (std::isfinite(v) && v > 0.0) {
          self->duration_sec = v;
          state_changed = true;
        }
      } else if (std::strcmp(prop->name, "pause") == 0 &&
                 prop->format == MPV_FORMAT_FLAG) {
        self->paused = (*static_cast<int*>(prop->data)) != 0;
        state_changed = true;
      } else if (std::strcmp(prop->name, "paused-for-cache") == 0 &&
                 prop->format == MPV_FORMAT_FLAG) {
        self->buffering = (*static_cast<int*>(prop->data)) != 0;
        state_changed = true;
      } else if (std::strcmp(prop->name, "eof-reached") == 0 &&
                 prop->format == MPV_FORMAT_FLAG) {
        self->completed = (*static_cast<int*>(prop->data)) != 0;
        state_changed = true;
      } else if (std::strcmp(prop->name, "volume") == 0 &&
                 prop->format == MPV_FORMAT_DOUBLE) {
        const double v = *static_cast<double*>(prop->data);
        if (std::isfinite(v)) {
          self->volume = v;
          state_changed = true;
        }
      } else if (std::strcmp(prop->name, "aid") == 0 &&
                 prop->format == MPV_FORMAT_STRING) {
        const char* s = *static_cast<char**>(prop->data);
        self->selected_audio = s != nullptr ? s : "auto";
        tracks_changed = true;
      } else if (std::strcmp(prop->name, "sid") == 0 &&
                 prop->format == MPV_FORMAT_STRING) {
        const char* s = *static_cast<char**>(prop->data);
        self->selected_subtitle = s != nullptr ? s : "no";
        tracks_changed = true;
      } else if (std::strcmp(prop->name, "track-list") == 0) {
        tracks_changed = true;
      }

      if (state_changed) {
        EmitStateLocked(self);
      }
      g_mutex_unlock(&self->lock);

      if (tracks_changed) {
        EmitTracks(self);
      }
    }
  }
}

static bool QueryVideoSize(mpv_handle* mpv,
                           int32_t* out_width,
                           int32_t* out_height) {
  mpv_node params;
  if (mpv_get_property(mpv, "video-out-params", MPV_FORMAT_NODE, &params) < 0) {
    return false;
  }
  int64_t dw = 0;
  int64_t dh = 0;
  int64_t rotate = 0;
  if (params.format == MPV_FORMAT_NODE_MAP && params.u.list != nullptr) {
    for (int32_t i = 0; i < params.u.list->num; ++i) {
      const char* key = params.u.list->keys[i];
      const mpv_node& value = params.u.list->values[i];
      if (value.format == MPV_FORMAT_INT64) {
        if (std::strcmp(key, "dw") == 0) {
          dw = value.u.int64;
        } else if (std::strcmp(key, "dh") == 0) {
          dh = value.u.int64;
        } else if (std::strcmp(key, "rotate") == 0) {
          rotate = value.u.int64;
        }
      }
    }
  }
  mpv_free_node_contents(&params);

  const int64_t w = (rotate == 0 || rotate == 180) ? dw : dh;
  const int64_t h = (rotate == 0 || rotate == 180) ? dh : dw;
  if (w <= 0 || h <= 0) {
    return false;
  }
  *out_width = static_cast<int32_t>(w);
  *out_height = static_cast<int32_t>(h);
  return true;
}

static EGLConfig ChooseCompatibleEglConfig(EGLDisplay display,
                                           EGLContext flutter_context) {
  EGLConfig config = nullptr;
  EGLint config_id = 0;
  if (eglQueryContext(display, flutter_context, EGL_CONFIG_ID, &config_id) &&
      config_id > 0) {
    EGLint num_configs = 0;
    EGLint attribs[] = {EGL_CONFIG_ID, config_id, EGL_NONE};
    if (eglChooseConfig(display, attribs, &config, 1, &num_configs) &&
        num_configs > 0) {
      return config;
    }
  }

  const EGLint gles3_attribs[] = {
      EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
      EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
      EGL_RED_SIZE, 8,
      EGL_GREEN_SIZE, 8,
      EGL_BLUE_SIZE, 8,
      EGL_ALPHA_SIZE, 8,
      EGL_NONE,
  };
  EGLint num_configs = 0;
  if (eglChooseConfig(display, gles3_attribs, &config, 1, &num_configs) &&
      num_configs > 0) {
    return config;
  }

  const EGLint gles2_attribs[] = {
      EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
      EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
      EGL_RED_SIZE, 8,
      EGL_GREEN_SIZE, 8,
      EGL_BLUE_SIZE, 8,
      EGL_ALPHA_SIZE, 8,
      EGL_NONE,
  };
  if (eglChooseConfig(display, gles2_attribs, &config, 1, &num_configs) &&
      num_configs > 0) {
    return config;
  }
  return nullptr;
}

static bool InitHardwareOnRasterThread(CinematexLinuxMpvPlayer* self,
                                       EGLDisplay flutter_display,
                                       EGLContext flutter_context,
                                       EGLSurface flutter_draw,
                                       EGLSurface flutter_read) {
  self->init_attempted = true;

  if (flutter_display == EGL_NO_DISPLAY || flutter_context == EGL_NO_CONTEXT) {
    g_printerr(
        "cinematex: LinuxLibmpvPlayer: No active EGL display/context on raster "
        "thread.\n");
    return false;
  }
  if (!EnsureEglImageExtensions()) {
    g_printerr(
        "cinematex: LinuxLibmpvPlayer: Missing EGLImageKHR / "
        "glEGLImageTargetTexture2DOES extensions.\n");
    return false;
  }

  eglBindAPI(EGL_OPENGL_ES_API);
  EGLConfig config = ChooseCompatibleEglConfig(flutter_display, flutter_context);
  if (config == nullptr) {
    g_printerr(
        "cinematex: LinuxLibmpvPlayer: Failed to choose EGL config (0x%x).\n",
        eglGetError());
    return false;
  }

  int gles_version = 3;
  EGLint gles3_ctx_attribs[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
  EGLContext isolated_ctx = eglCreateContext(flutter_display, config,
                                             EGL_NO_CONTEXT, gles3_ctx_attribs);
  if (isolated_ctx == EGL_NO_CONTEXT) {
    gles_version = 2;
    EGLint gles2_ctx_attribs[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
    isolated_ctx = eglCreateContext(flutter_display, config, EGL_NO_CONTEXT,
                                    gles2_ctx_attribs);
  }
  if (isolated_ctx == EGL_NO_CONTEXT) {
    g_printerr(
        "cinematex: LinuxLibmpvPlayer: eglCreateContext failed (0x%x).\n",
        eglGetError());
    return false;
  }

  EGLSurface isolated_surface = EGL_NO_SURFACE;
  if (!eglMakeCurrent(flutter_display, EGL_NO_SURFACE, EGL_NO_SURFACE,
                      isolated_ctx)) {
    EGLint pbuffer_attribs[] = {EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE};
    isolated_surface =
        eglCreatePbufferSurface(flutter_display, config, pbuffer_attribs);
    if (isolated_surface == EGL_NO_SURFACE ||
        !eglMakeCurrent(flutter_display, isolated_surface, isolated_surface,
                        isolated_ctx)) {
      g_printerr(
          "cinematex: LinuxLibmpvPlayer: eglMakeCurrent failed (0x%x).\n",
          eglGetError());
      if (isolated_surface != EGL_NO_SURFACE) {
        eglDestroySurface(flutter_display, isolated_surface);
      }
      eglDestroyContext(flutter_display, isolated_ctx);
      eglMakeCurrent(flutter_display, flutter_draw, flutter_read,
                     flutter_context);
      return false;
    }
  }

  mpv_opengl_init_params gl_init_params{GetMpvGlProcAddress, nullptr};
  mpv_render_param params[] = {
      {MPV_RENDER_PARAM_API_TYPE,
       const_cast<char*>(MPV_RENDER_API_TYPE_OPENGL)},
      {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl_init_params},
      {MPV_RENDER_PARAM_INVALID, nullptr},
      {MPV_RENDER_PARAM_INVALID, nullptr},
  };
  if (self->wl_display != nullptr) {
    params[2].type = MPV_RENDER_PARAM_WL_DISPLAY;
    params[2].data = self->wl_display;
  } else if (self->x11_display != nullptr) {
    params[2].type = MPV_RENDER_PARAM_X11_DISPLAY;
    params[2].data = self->x11_display;
  }

  const int rc =
      mpv_render_context_create(&self->render_context, self->mpv, params);

  eglMakeCurrent(flutter_display, flutter_draw, flutter_read, flutter_context);

  if (rc < 0 || self->render_context == nullptr) {
    g_printerr(
        "cinematex: LinuxLibmpvPlayer: mpv_render_context_create failed (%d).\n",
        rc);
    if (isolated_surface != EGL_NO_SURFACE) {
      eglDestroySurface(flutter_display, isolated_surface);
    }
    eglDestroyContext(flutter_display, isolated_ctx);
    return false;
  }

  self->egl_display = flutter_display;
  self->egl_context = isolated_ctx;
  self->egl_surface = isolated_surface;
  self->hw_initialized = true;

  mpv_render_context_set_update_callback(self->render_context,
                                         MpvRenderUpdateCallback, self);

  g_print(
      "cinematex: LinuxLibmpvPlayer: H/W rendering ready (GLES%d, %s).\n",
      gles_version,
      self->wl_display != nullptr
          ? "Wayland"
          : (self->x11_display != nullptr ? "X11" : "generic"));

  // Start any deferred open() now that mpv_render_context is guaranteed ready.
  if (!self->pending_uri.empty()) {
    const std::string uri = std::move(self->pending_uri);
    const int64_t start_sec = self->pending_start_sec;
    self->pending_uri.clear();
    self->pending_start_sec = 0;
    StartLoadFileLocked(self, uri, start_sec);
  }
  return true;
}

static void EnsureDummyFlutterTexture(CinematexLinuxMpvPlayer* self,
                                      uint32_t* target,
                                      uint32_t* name,
                                      uint32_t* width,
                                      uint32_t* height) {
  if (self->flutter_texture == 0) {
    glGenTextures(1, &self->flutter_texture);
    glBindTexture(GL_TEXTURE_2D, self->flutter_texture);
    const uint8_t black_pixel[4] = {0, 0, 0, 255};
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE,
                 black_pixel);
    glBindTexture(GL_TEXTURE_2D, 0);
  }
  *target = GL_TEXTURE_2D;
  *name = self->flutter_texture;
  *width = 1;
  *height = 1;
}

static gboolean CinematexLinuxMpvPlayerPopulate(FlTextureGL* texture,
                                                uint32_t* target,
                                                uint32_t* name,
                                                uint32_t* width,
                                                uint32_t* height,
                                                GError** /*error*/) {
  auto* self = CINEMATEX_LINUX_MPV_PLAYER(texture);
  g_mutex_lock(&self->lock);

  if (self->destroyed.load(std::memory_order_acquire) || self->mpv == nullptr) {
    EnsureDummyFlutterTexture(self, target, name, width, height);
    g_mutex_unlock(&self->lock);
    return TRUE;
  }

  EGLDisplay flutter_display = eglGetCurrentDisplay();
  EGLContext flutter_context = eglGetCurrentContext();
  EGLSurface flutter_draw = eglGetCurrentSurface(EGL_DRAW);
  EGLSurface flutter_read = eglGetCurrentSurface(EGL_READ);

  if (!self->init_attempted) {
    InitHardwareOnRasterThread(self, flutter_display, flutter_context,
                               flutter_draw, flutter_read);
  }

  if (!self->hw_initialized || self->render_context == nullptr) {
    EnsureDummyFlutterTexture(self, target, name, width, height);
    g_mutex_unlock(&self->lock);
    return TRUE;
  }

  // Always call mpv_render_context_update() to re-arm MpvRenderUpdateCallback.
  mpv_render_context_update(self->render_context);

  int32_t required_width = 0;
  int32_t required_height = 0;
  if (!QueryVideoSize(self->mpv, &required_width, &required_height)) {
    EnsureDummyFlutterTexture(self, target, name, width, height);
    g_mutex_unlock(&self->lock);
    return TRUE;
  }

  const bool needs_alloc = self->fbo == 0 || self->mpv_texture == 0 ||
                           self->egl_image == EGL_NO_IMAGE_KHR ||
                           self->current_width != required_width ||
                           self->current_height != required_height;

  if (needs_alloc) {
    eglMakeCurrent(self->egl_display, self->egl_surface, self->egl_surface,
                   self->egl_context);

    if (self->egl_image != EGL_NO_IMAGE_KHR) {
      g_egl_destroy_image_khr(self->egl_display, self->egl_image);
      self->egl_image = EGL_NO_IMAGE_KHR;
    }
    if (self->mpv_texture != 0) {
      glDeleteTextures(1, &self->mpv_texture);
      self->mpv_texture = 0;
    }
    if (self->fbo != 0) {
      glDeleteFramebuffers(1, &self->fbo);
      self->fbo = 0;
    }

    glGenFramebuffers(1, &self->fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, self->fbo);

    glGenTextures(1, &self->mpv_texture);
    glBindTexture(GL_TEXTURE_2D, self->mpv_texture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, required_width, required_height, 0,
                 GL_RGBA, GL_UNSIGNED_BYTE, nullptr);

    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D,
                           self->mpv_texture, 0);
    const GLenum fbo_status = glCheckFramebufferStatus(GL_FRAMEBUFFER);

    const EGLint egl_image_attribs[] = {EGL_NONE};
    self->egl_image = g_egl_create_image_khr(
        self->egl_display, self->egl_context, EGL_GL_TEXTURE_2D_KHR,
        reinterpret_cast<EGLClientBuffer>(
            static_cast<uintptr_t>(self->mpv_texture)),
        egl_image_attribs);

    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glBindTexture(GL_TEXTURE_2D, 0);
    glFinish();

    eglMakeCurrent(flutter_display, flutter_draw, flutter_read,
                   flutter_context);

    if (self->egl_image == EGL_NO_IMAGE_KHR) {
      g_printerr(
          "cinematex: LinuxLibmpvPlayer: eglCreateImageKHR failed (0x%x).\n",
          eglGetError());
      EnsureDummyFlutterTexture(self, target, name, width, height);
      g_mutex_unlock(&self->lock);
      return TRUE;
    }

    if (self->flutter_texture != 0) {
      glDeleteTextures(1, &self->flutter_texture);
      self->flutter_texture = 0;
    }

    glGenTextures(1, &self->flutter_texture);
    glBindTexture(GL_TEXTURE_2D, self->flutter_texture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    g_gl_egl_image_target_texture_2d_oes(GL_TEXTURE_2D, self->egl_image);
    glBindTexture(GL_TEXTURE_2D, 0);

    self->current_width = required_width;
    self->current_height = required_height;

    g_print("cinematex: LinuxLibmpvPlayer: Allocated %dx%d (fbo=0x%x).\n",
            required_width, required_height, fbo_status);

    if (self->channel != nullptr) {
      auto* p = new ResizeDispatchPayload{
          FL_METHOD_CHANNEL(g_object_ref(self->channel)),
          self->texture_id,
          required_width,
          required_height,
      };
      g_idle_add(DispatchResizeOnMainThread, p);
    }
  }

  eglMakeCurrent(self->egl_display, self->egl_surface, self->egl_surface,
                 self->egl_context);
  glBindFramebuffer(GL_FRAMEBUFFER, self->fbo);

  mpv_opengl_fbo fbo{static_cast<int>(self->fbo), required_width,
                     required_height, 0};
  int flip_y = 0;
  mpv_render_param render_params[] = {
      {MPV_RENDER_PARAM_OPENGL_FBO, &fbo},
      {MPV_RENDER_PARAM_FLIP_Y, &flip_y},
      {MPV_RENDER_PARAM_INVALID, nullptr},
  };
  const int render_rc =
      mpv_render_context_render(self->render_context, render_params);

  glBindFramebuffer(GL_FRAMEBUFFER, 0);
  // Ensure GPU writes to the EGLImage complete before Impeller samples it.
  glFinish();

  if (!self->logged_first_render) {
    self->logged_first_render = true;
    char* hwdec_cur = mpv_get_property_string(self->mpv, "hwdec-current");
    g_print("cinematex: LinuxLibmpvPlayer: First frame rc=%d, hwdec=%s.\n",
            render_rc, hwdec_cur != nullptr ? hwdec_cur : "no");
    if (hwdec_cur != nullptr) {
      mpv_free(hwdec_cur);
    }
  }

  eglMakeCurrent(flutter_display, flutter_draw, flutter_read, flutter_context);

  *target = GL_TEXTURE_2D;
  *name = self->flutter_texture;
  *width = static_cast<uint32_t>(self->current_width);
  *height = static_cast<uint32_t>(self->current_height);

  g_mutex_unlock(&self->lock);
  return TRUE;
}

static void CleanupPlayerResources(CinematexLinuxMpvPlayer* self) {
  self->destroyed.store(true, std::memory_order_release);

  if (self->mpv != nullptr) {
    mpv_wakeup(self->mpv);
  }
  if (self->event_thread_started && self->event_thread.joinable()) {
    self->event_thread.join();
    self->event_thread_started = false;
  }

  g_mutex_lock(&self->lock);

  EGLDisplay prev_display = eglGetCurrentDisplay();
  EGLContext prev_context = eglGetCurrentContext();
  EGLSurface prev_draw = eglGetCurrentSurface(EGL_DRAW);
  EGLSurface prev_read = eglGetCurrentSurface(EGL_READ);

  if (self->egl_display != EGL_NO_DISPLAY &&
      self->egl_context != EGL_NO_CONTEXT) {
    eglMakeCurrent(self->egl_display, self->egl_surface, self->egl_surface,
                   self->egl_context);

    if (self->render_context != nullptr) {
      mpv_render_context_set_update_callback(self->render_context, nullptr,
                                             nullptr);
      mpv_render_context_free(self->render_context);
      self->render_context = nullptr;
    }
    if (self->mpv_texture != 0) {
      glDeleteTextures(1, &self->mpv_texture);
      self->mpv_texture = 0;
    }
    if (self->fbo != 0) {
      glDeleteFramebuffers(1, &self->fbo);
      self->fbo = 0;
    }
    if (self->egl_image != EGL_NO_IMAGE_KHR &&
        g_egl_destroy_image_khr != nullptr) {
      g_egl_destroy_image_khr(self->egl_display, self->egl_image);
      self->egl_image = EGL_NO_IMAGE_KHR;
    }

    if (prev_context != EGL_NO_CONTEXT) {
      eglMakeCurrent(prev_display, prev_draw, prev_read, prev_context);
    } else {
      eglMakeCurrent(self->egl_display, EGL_NO_SURFACE, EGL_NO_SURFACE,
                     EGL_NO_CONTEXT);
    }

    if (self->egl_surface != EGL_NO_SURFACE) {
      eglDestroySurface(self->egl_display, self->egl_surface);
      self->egl_surface = EGL_NO_SURFACE;
    }
    eglDestroyContext(self->egl_display, self->egl_context);
    self->egl_context = EGL_NO_CONTEXT;
  } else if (self->render_context != nullptr) {
    mpv_render_context_set_update_callback(self->render_context, nullptr,
                                           nullptr);
    mpv_render_context_free(self->render_context);
    self->render_context = nullptr;
  }

  if (self->mpv != nullptr) {
    mpv_terminate_destroy(self->mpv);
    self->mpv = nullptr;
  }

  self->hw_initialized = false;
  g_mutex_unlock(&self->lock);
}

static void CinematexLinuxMpvPlayerDispose(GObject* object) {
  auto* self = CINEMATEX_LINUX_MPV_PLAYER(object);
  CleanupPlayerResources(self);
  if (self->channel != nullptr) {
    g_object_unref(self->channel);
    self->channel = nullptr;
  }
  g_mutex_clear(&self->lock);
  G_OBJECT_CLASS(cinematex_linux_mpv_player_parent_class)->dispose(object);
}

static void cinematex_linux_mpv_player_class_init(
    CinematexLinuxMpvPlayerClass* klass) {
  FL_TEXTURE_GL_CLASS(klass)->populate = CinematexLinuxMpvPlayerPopulate;
  G_OBJECT_CLASS(klass)->dispose = CinematexLinuxMpvPlayerDispose;
}

static void cinematex_linux_mpv_player_init(CinematexLinuxMpvPlayer* self) {
  g_mutex_init(&self->lock);
  self->destroyed.store(false, std::memory_order_relaxed);
  self->texture_registrar = nullptr;
  self->channel = nullptr;
  self->texture_id = 0;
  self->mpv = nullptr;
  self->render_context = nullptr;
  self->event_thread_started = false;
  self->wl_display = nullptr;
  self->x11_display = nullptr;
  self->egl_display = EGL_NO_DISPLAY;
  self->egl_context = EGL_NO_CONTEXT;
  self->egl_surface = EGL_NO_SURFACE;
  self->init_attempted = false;
  self->hw_initialized = false;
  self->pending_start_sec = 0;
  self->pending_seek_sec = 0;
  self->position_sec = 0.0;
  self->duration_sec = 0.0;
  self->paused = true;
  self->buffering = true;
  self->completed = false;
  self->volume = 100.0;
  self->selected_audio = "auto";
  self->selected_subtitle = "no";
  self->flutter_texture = 0;
  self->fbo = 0;
  self->mpv_texture = 0;
  self->egl_image = EGL_NO_IMAGE_KHR;
  self->current_width = 0;
  self->current_height = 0;
  self->logged_first_render = false;
}

static mpv_handle* CreateConfiguredMpv() {
  std::setlocale(LC_NUMERIC, "C");
  mpv_handle* mpv = mpv_create();
  if (mpv == nullptr) return nullptr;

  mpv_set_option_string(mpv, "vo", "libmpv");
  mpv_set_option_string(mpv, "vid", "auto");
  mpv_set_option_string(mpv, "hwdec", "vaapi,auto-safe");
  mpv_set_option_string(mpv, "video-sync", "audio");
  mpv_set_option_string(mpv, "keep-open", "yes");
  mpv_set_option_string(mpv, "idle", "yes");
  mpv_set_option_string(mpv, "load-unsafe-playlists", "yes");
  mpv_set_option_string(mpv, "network-timeout", "10");
  mpv_set_option_string(mpv, "cache", "yes");
  mpv_set_option_string(mpv, "cache-on-disk", "no");
  mpv_set_option_string(mpv, "demuxer-max-bytes", "134217728");
  mpv_set_option_string(mpv, "demuxer-max-back-bytes", "33554432");
  mpv_set_option_string(mpv, "demuxer-readahead-secs", "20");
  mpv_set_option_string(mpv, "framedrop", "vo");
  mpv_set_option_string(mpv, "scale", "spline36");
  mpv_set_option_string(mpv, "cscale", "spline36");
  mpv_set_option_string(mpv, "dscale", "mitchell");
  mpv_set_option_string(mpv, "correct-downscaling", "yes");
  mpv_set_option_string(mpv, "linear-downscaling", "yes");
  mpv_set_option_string(mpv, "sigmoid-upscaling", "yes");
  mpv_set_option_string(mpv, "dither-depth", "auto");
  mpv_set_option_string(mpv, "deband", "yes");
  mpv_set_option_string(mpv, "deband-iterations", "1");
  mpv_set_option_string(mpv, "deband-threshold", "35");
  mpv_set_option_string(mpv, "deband-range", "16");
  mpv_set_option_string(mpv, "tone-mapping", "bt.2390");
  mpv_set_option_string(mpv, "target-colorspace-hint", "no");
  mpv_request_log_messages(mpv, "warn");

  if (mpv_initialize(mpv) < 0) {
    mpv_terminate_destroy(mpv);
    return nullptr;
  }

  mpv_observe_property(mpv, 0, "time-pos", MPV_FORMAT_DOUBLE);
  mpv_observe_property(mpv, 0, "duration", MPV_FORMAT_DOUBLE);
  mpv_observe_property(mpv, 0, "pause", MPV_FORMAT_FLAG);
  mpv_observe_property(mpv, 0, "paused-for-cache", MPV_FORMAT_FLAG);
  mpv_observe_property(mpv, 0, "eof-reached", MPV_FORMAT_FLAG);
  mpv_observe_property(mpv, 0, "volume", MPV_FORMAT_DOUBLE);
  mpv_observe_property(mpv, 0, "aid", MPV_FORMAT_STRING);
  mpv_observe_property(mpv, 0, "sid", MPV_FORMAT_STRING);
  mpv_observe_property(mpv, 0, "track-list", MPV_FORMAT_NONE);

  return mpv;
}

struct LinuxMpvPluginState {
  FlTextureRegistrar* texture_registrar;
  FlMethodChannel* channel;
  std::unordered_map<int64_t, CinematexLinuxMpvPlayer*> players;
};

static void PluginStateDestroy(gpointer user_data) {
  auto* state = static_cast<LinuxMpvPluginState*>(user_data);
  for (auto& kv : state->players) {
    fl_texture_registrar_unregister_texture(state->texture_registrar,
                                            FL_TEXTURE(kv.second));
    CleanupPlayerResources(kv.second);
    g_object_unref(kv.second);
  }
  state->players.clear();
  if (state->channel != nullptr) {
    g_object_unref(state->channel);
  }
  delete state;
}

static CinematexLinuxMpvPlayer* FindPlayer(LinuxMpvPluginState* state,
                                           FlValue* args) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    return nullptr;
  }
  FlValue* id_val = fl_value_lookup_string(args, "textureId");
  if (id_val == nullptr || fl_value_get_type(id_val) != FL_VALUE_TYPE_INT) {
    return nullptr;
  }
  auto it = state->players.find(fl_value_get_int(id_val));
  return it != state->players.end() ? it->second : nullptr;
}

static void HandleMethodCall(FlMethodChannel* /*channel*/,
                             FlMethodCall* method_call,
                             gpointer user_data) {
  auto* state = static_cast<LinuxMpvPluginState*>(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  g_autoptr(FlMethodResponse) response = nullptr;

  if (std::strcmp(method, "create") == 0) {
    mpv_handle* mpv = CreateConfiguredMpv();
    if (mpv == nullptr) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "MPV_INIT_FAILED", "Failed to create/initialize libmpv.", nullptr));
    } else {
      auto* player = CINEMATEX_LINUX_MPV_PLAYER(
          g_object_new(cinematex_linux_mpv_player_get_type(), nullptr));
      player->texture_registrar = state->texture_registrar;
      player->channel = FL_METHOD_CHANNEL(g_object_ref(state->channel));
      player->mpv = mpv;

      GdkDisplay* display = gdk_display_get_default();
      if (display != nullptr) {
        if (GDK_IS_WAYLAND_DISPLAY(display)) {
          player->wl_display = gdk_wayland_display_get_wl_display(display);
        } else if (GDK_IS_X11_DISPLAY(display)) {
          player->x11_display = gdk_x11_display_get_xdisplay(display);
        }
      }

      if (!fl_texture_registrar_register_texture(state->texture_registrar,
                                                 FL_TEXTURE(player))) {
        g_object_unref(player);
        response = FL_METHOD_RESPONSE(fl_method_error_response_new(
            "REGISTER_FAILED", "Failed to register FlTextureGL.", nullptr));
      } else {
        const int64_t texture_id = fl_texture_get_id(FL_TEXTURE(player));
        player->texture_id = texture_id;
        state->players[texture_id] = player;
        player->event_thread_started = true;
        player->event_thread = std::thread(EventLoop, player);
        fl_texture_registrar_mark_texture_frame_available(
            state->texture_registrar, FL_TEXTURE(player));
        g_autoptr(FlValue) result = fl_value_new_int(texture_id);
        response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
      }
    }
  } else if (std::strcmp(method, "open") == 0) {
    CinematexLinuxMpvPlayer* player = FindPlayer(state, args);
    FlValue* uri_val =
        (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP)
            ? fl_value_lookup_string(args, "uri")
            : nullptr;
    FlValue* start_val =
        (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP)
            ? fl_value_lookup_string(args, "startPositionSec")
            : nullptr;
    if (player != nullptr && uri_val != nullptr &&
        fl_value_get_type(uri_val) == FL_VALUE_TYPE_STRING) {
      const std::string uri(fl_value_get_string(uri_val));
      const int64_t start_sec =
          (start_val != nullptr &&
           fl_value_get_type(start_val) == FL_VALUE_TYPE_INT)
              ? fl_value_get_int(start_val)
              : 0;
      g_mutex_lock(&player->lock);
      if (player->hw_initialized && player->render_context != nullptr) {
        StartLoadFileLocked(player, uri, start_sec);
      } else {
        player->pending_uri = uri;
        player->pending_start_sec = start_sec;
      }
      g_mutex_unlock(&player->lock);
      fl_texture_registrar_mark_texture_frame_available(
          state->texture_registrar, FL_TEXTURE(player));
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "playOrPause") == 0) {
    if (CinematexLinuxMpvPlayer* player = FindPlayer(state, args)) {
      if (player->mpv != nullptr) {
        const char* cmd[] = {"cycle", "pause", nullptr};
        mpv_command_async(player->mpv, 0, cmd);
      }
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "pause") == 0) {
    if (CinematexLinuxMpvPlayer* player = FindPlayer(state, args)) {
      if (player->mpv != nullptr) {
        int flag = 1;
        mpv_set_property_async(player->mpv, 0, "pause", MPV_FORMAT_FLAG, &flag);
      }
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "seek") == 0) {
    if (CinematexLinuxMpvPlayer* player = FindPlayer(state, args)) {
      FlValue* pos_val = fl_value_lookup_string(args, "positionMs");
      if (player->mpv != nullptr && pos_val != nullptr &&
          fl_value_get_type(pos_val) == FL_VALUE_TYPE_INT) {
        double sec = static_cast<double>(fl_value_get_int(pos_val)) / 1000.0;
        if (sec < 0.0) sec = 0.0;
        mpv_set_property_async(player->mpv, 0, "time-pos", MPV_FORMAT_DOUBLE,
                               &sec);
      }
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "setVolume") == 0) {
    if (CinematexLinuxMpvPlayer* player = FindPlayer(state, args)) {
      FlValue* vol_val = fl_value_lookup_string(args, "volume");
      if (player->mpv != nullptr && vol_val != nullptr &&
          fl_value_get_type(vol_val) == FL_VALUE_TYPE_FLOAT) {
        double vol = fl_value_get_float(vol_val);
        mpv_set_property_async(player->mpv, 0, "volume", MPV_FORMAT_DOUBLE,
                               &vol);
      }
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "setAudioTrack") == 0) {
    if (CinematexLinuxMpvPlayer* player = FindPlayer(state, args)) {
      FlValue* id_val = fl_value_lookup_string(args, "id");
      if (player->mpv != nullptr && id_val != nullptr &&
          fl_value_get_type(id_val) == FL_VALUE_TYPE_STRING) {
        mpv_set_property_string(player->mpv, "aid",
                                fl_value_get_string(id_val));
      }
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "setSubtitleTrack") == 0) {
    if (CinematexLinuxMpvPlayer* player = FindPlayer(state, args)) {
      FlValue* id_val = fl_value_lookup_string(args, "id");
      if (player->mpv != nullptr && id_val != nullptr &&
          fl_value_get_type(id_val) == FL_VALUE_TYPE_STRING) {
        mpv_set_property_string(player->mpv, "sid",
                                fl_value_get_string(id_val));
      }
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "setExternalSubtitle") == 0) {
    if (CinematexLinuxMpvPlayer* player = FindPlayer(state, args)) {
      FlValue* uri_val = fl_value_lookup_string(args, "uri");
      if (player->mpv != nullptr && uri_val != nullptr &&
          fl_value_get_type(uri_val) == FL_VALUE_TYPE_STRING) {
        const char* cmd[] = {"sub-add", fl_value_get_string(uri_val), "select",
                             nullptr};
        mpv_command_async(player->mpv, 0, cmd);
      }
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "applyHdrMode") == 0) {
    if (CinematexLinuxMpvPlayer* player = FindPlayer(state, args)) {
      FlValue* mode_val = fl_value_lookup_string(args, "mode");
      if (player->mpv != nullptr && mode_val != nullptr &&
          fl_value_get_type(mode_val) == FL_VALUE_TYPE_STRING) {
        const char* mode = fl_value_get_string(mode_val);
        if (std::strcmp(mode, "forceSdr") == 0) {
          mpv_set_property_string(player->mpv, "tone-mapping", "hable");
          mpv_set_property_string(player->mpv, "target-colorspace-hint", "no");
        } else if (std::strcmp(mode, "hdr") == 0) {
          mpv_set_property_string(player->mpv, "tone-mapping", "clip");
          mpv_set_property_string(player->mpv, "target-colorspace-hint", "yes");
        } else {
          mpv_set_property_string(player->mpv, "tone-mapping", "bt.2390");
          mpv_set_property_string(player->mpv, "target-colorspace-hint", "no");
        }
      }
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (std::strcmp(method, "dispose") == 0) {
    FlValue* id_val =
        (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP)
            ? fl_value_lookup_string(args, "textureId")
            : nullptr;
    if (id_val != nullptr && fl_value_get_type(id_val) == FL_VALUE_TYPE_INT) {
      const int64_t texture_id = fl_value_get_int(id_val);
      auto it = state->players.find(texture_id);
      if (it != state->players.end()) {
        CinematexLinuxMpvPlayer* player = it->second;
        state->players.erase(it);
        fl_texture_registrar_unregister_texture(state->texture_registrar,
                                                FL_TEXTURE(player));
        CleanupPlayerResources(player);
        g_object_unref(player);
      }
    }
    g_autoptr(FlValue) result = fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(method_call, response, nullptr);
}

void cinematex_linux_mpv_player_register_with_registrar(
    FlPluginRegistrar* registrar) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar),
      "dev.cinematex.app/linux_mpv_player", FL_METHOD_CODEC(codec));

  auto* state = new LinuxMpvPluginState{
      fl_plugin_registrar_get_texture_registrar(registrar),
      channel,
      {},
  };

  fl_method_channel_set_method_call_handler(channel, HandleMethodCall, state,
                                            PluginStateDestroy);
}
