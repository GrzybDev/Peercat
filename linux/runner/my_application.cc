#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <gio/gdesktopappinfo.h>
#ifdef GDK_WINDOWING_X11
#include <X11/Xlib.h>
#include <X11/Xproto.h>
#include <gdk/gdkx.h>
#endif

#include <cstring>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr char kMinimizedFlag[] = "--minimized";
constexpr char kDesktopId[] = APPLICATION_ID ".desktop";

// The states in which the window manager sizes the whole window itself.
constexpr int kFittedStates =
    GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_FULLSCREEN |
    GDK_WINDOW_STATE_TILED | GDK_WINDOW_STATE_TOP_TILED |
    GDK_WINDOW_STATE_RIGHT_TILED | GDK_WINDOW_STATE_BOTTOM_TILED |
    GDK_WINDOW_STATE_LEFT_TILED;

// How long a fitted state waits for the window manager's size.
constexpr guint kFittedSizeWaitMs = 300;

#ifdef GDK_WINDOWING_X11
XErrorHandler previous_x_error_handler = nullptr;

// nativeapi grabs the global shortcut without trapping X errors, and an
// untrapped error ends the process; a combination that another program
// holds only leaves the shortcut without effect.
int x_error_handler(Display* display, XErrorEvent* event) {
  if (event->request_code == X_GrabKey && event->error_code == BadAccess) {
    return 0;
  }
  return previous_x_error_handler != nullptr
             ? previous_x_error_handler(display, event)
             : 0;
}
#endif

}  // namespace

struct _MyApplication {
  GtkApplication parent_instance;
  GtkWindow* window;
  // Whether the window draws its own frame: nativeapi keeps a shadow margin
  // around a window without a title bar, which only a compositor shows as
  // transparent.
  gboolean own_frame;
  FlMethodChannel* system_channel;
  // The arguments of later launches that Dart has not received yet.
  GPtrArray* pending_launches;
  // Whether Dart listens for later launches.
  gboolean dart_ready;
  // A maximised or tiled state waiting for its size, and the wait's timeout.
  GdkEvent* held_state;
  guint held_state_timeout;
  // Whether the held state is being delivered.
  gboolean releasing_state;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static gboolean has_minimized_flag(gchar** arguments) {
  for (gchar** argument = arguments; *argument != nullptr; argument++) {
    if (g_strcmp0(*argument, kMinimizedFlag) == 0) {
      return TRUE;
    }
  }
  return FALSE;
}

// Hands the launches received so far to Dart once it listens for them.
static void deliver_launches(MyApplication* self) {
  if (!self->dart_ready || self->system_channel == nullptr) {
    return;
  }
  for (guint i = 0; i < self->pending_launches->len; i++) {
    gchar** arguments =
        static_cast<gchar**>(g_ptr_array_index(self->pending_launches, i));
    g_autoptr(FlValue) list = fl_value_new_list();
    for (gchar** argument = arguments; *argument != nullptr; argument++) {
      fl_value_append_take(list, fl_value_new_string(*argument));
    }
    fl_method_channel_invoke_method(self->system_channel, "launch", list,
                                    nullptr, nullptr, nullptr);
  }
  g_ptr_array_set_size(self->pending_launches, 0);
}

// The program the desktop opens each of |types| with: its desktop file id
// and its name, or null for a type with none.
static FlValue* defaults_of(FlValue* types) {
  g_autoptr(FlValue) result = fl_value_new_map();
  for (size_t i = 0; i < fl_value_get_length(types); i++) {
    const gchar* type = fl_value_get_string(fl_value_get_list_value(types, i));
    g_autoptr(GAppInfo) chosen = g_app_info_get_default_for_type(type, FALSE);
    if (chosen == nullptr) {
      fl_value_set_string_take(result, type, fl_value_new_null());
      continue;
    }
    // A program without a desktop file has no id.
    const gchar* id = g_app_info_get_id(chosen);
    g_autoptr(FlValue) app = fl_value_new_map();
    fl_value_set_string_take(app, "id",
                             fl_value_new_string(id != nullptr ? id : ""));
    fl_value_set_string_take(app, "name",
                             fl_value_new_string(g_app_info_get_name(chosen)));
    fl_value_set_string(result, type, app);
  }
  return fl_value_ref(result);
}

// Makes Peercat the default for each of |types|, after the user's click.
static gboolean make_default(FlValue* types, GError** error) {
  g_autoptr(GDesktopAppInfo) peercat = g_desktop_app_info_new(kDesktopId);
  if (peercat == nullptr) {
    g_set_error(error, G_IO_ERROR, G_IO_ERROR_NOT_FOUND,
                "%s is not installed", kDesktopId);
    return FALSE;
  }
  for (size_t i = 0; i < fl_value_get_length(types); i++) {
    const gchar* type = fl_value_get_string(fl_value_get_list_value(types, i));
    if (!g_app_info_set_as_default_for_type(G_APP_INFO(peercat), type,
                                            error)) {
      return FALSE;
    }
  }
  return TRUE;
}

static void system_method_cb(FlMethodChannel* channel,
                             FlMethodCall* method_call,
                             gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(method, "ready") == 0) {
    self->dart_ready = TRUE;
    deliver_launches(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "settings") == 0) {
    g_autoptr(FlValue) settings = fl_value_new_map();
    fl_value_set_string_take(settings, "ownFrame",
                             fl_value_new_bool(self->own_frame));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(settings));
  } else if (strcmp(method, "defaults") == 0 &&
             fl_value_get_type(args) == FL_VALUE_TYPE_LIST) {
    g_autoptr(FlValue) result = defaults_of(args);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (strcmp(method, "makeDefault") == 0 &&
             fl_value_get_type(args) == FL_VALUE_TYPE_LIST) {
    g_autoptr(GError) error = nullptr;
    response = make_default(args, &error)
                   ? FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr))
                   : FL_METHOD_RESPONSE(fl_method_error_response_new(
                         "default", error->message, nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

// Shows the window once Flutter has drawn into it, unless Peercat started
// hidden in the tray.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gchar** arguments = static_cast<gchar**>(
      g_object_get_data(G_OBJECT(self), "launch-arguments"));
  if (arguments == nullptr || !has_minimized_flag(arguments)) {
    gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
  }
}

static void release_held_state(MyApplication* self) {
  g_clear_handle_id(&self->held_state_timeout, g_source_remove);
  GdkEvent* event = self->held_state;
  if (event == nullptr) {
    return;
  }
  self->held_state = nullptr;
  self->releasing_state = TRUE;
  gtk_widget_event(GTK_WIDGET(self->window), event);
  self->releasing_state = FALSE;
  gdk_event_free(event);
}

static gboolean held_state_timeout_cb(gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  self->held_state_timeout = 0;
  release_held_state(self);
  return G_SOURCE_REMOVE;
}

// nativeapi takes the shadow margin away from a maximised or tiled window
// only when the window manager's size has come with the state, and X11
// window managers such as Mutter and Openbox send the state first; the
// state then waits for the size.
static gboolean window_state_cb(GtkWidget* widget, GdkEventWindowState* event,
                                gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  if (self->releasing_state) {
    return FALSE;
  }
  release_held_state(self);
  if ((event->changed_mask & kFittedStates) == 0 ||
      (event->new_window_state & kFittedStates) == 0) {
    return FALSE;
  }
  self->held_state = gdk_event_copy(reinterpret_cast<GdkEvent*>(event));
  self->held_state_timeout =
      g_timeout_add(kFittedSizeWaitMs, held_state_timeout_cb, self);
  return TRUE;
}

static gboolean configure_cb(GtkWidget* widget, GdkEventConfigure* event,
                             gpointer data) {
  release_held_state(MY_APPLICATION(data));
  return FALSE;
}

// Creates the window and the engine for the first launch.
static void create_window(MyApplication* self, gchar** arguments) {
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(self)));
  // With a compositor the app draws its own title bar and nativeapi removes
  // the system's.
  gtk_window_set_title(window, "Peercat");
  gtk_window_set_default_size(window, 1280, 720);
  // X11 panels that match no desktop entry show the window's own icon.
  g_autofree gchar* executable = g_file_read_link("/proc/self/exe", nullptr);
  if (executable != nullptr) {
    g_autofree gchar* bundle = g_path_get_dirname(executable);
    g_autofree gchar* icon =
        g_build_filename(bundle, "share", "icons", "hicolor", "256x256",
                         "apps", APPLICATION_ID ".png", nullptr);
    gtk_window_set_icon_from_file(window, icon, nullptr);
  }
  self->window = window;
  GdkScreen* screen = gtk_window_get_screen(window);
  GdkVisual* rgba = gdk_screen_get_rgba_visual(screen);
  self->own_frame = rgba != nullptr && gdk_screen_is_composited(screen);
  if (self->own_frame) {
    gtk_widget_set_visual(GTK_WIDGET(window), rgba);
    // Before nativeapi's handlers, which it connects later.
    g_signal_connect(window, "window-state-event", G_CALLBACK(window_state_cb),
                     self);
    g_signal_connect(window, "configure-event", G_CALLBACK(configure_cb), self);
  }
#ifdef GDK_WINDOWING_X11
  if (GDK_IS_X11_SCREEN(screen)) {
    previous_x_error_handler = XSetErrorHandler(x_error_handler);
  }
#endif

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(project, arguments);

  FlView* view = fl_view_new(project);
  // The app's background for the system's theme, behind the first frame.
  GtkSettings* gtk_settings = gtk_settings_get_default();
  gboolean dark = FALSE;
  g_autofree gchar* theme_name = nullptr;
  g_object_get(gtk_settings, "gtk-application-prefer-dark-theme", &dark,
               "gtk-theme-name", &theme_name, nullptr);
  g_autofree gchar* lower_theme =
      theme_name != nullptr ? g_ascii_strdown(theme_name, -1) : nullptr;
  dark = dark || (lower_theme != nullptr && g_strrstr(lower_theme, "dark"));
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, dark ? "#090E1A" : "#EDF0F6");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  g_object_set_data_full(G_OBJECT(self), "launch-arguments",
                         g_strdupv(arguments),
                         reinterpret_cast<GDestroyNotify>(g_strfreev));
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  FlPluginRegistry* registry = FL_PLUGIN_REGISTRY(view);
  fl_register_plugins(registry);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->system_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "dev.grzyb.peercat/system", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->system_channel,
                                            system_method_cb, self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::command_line. The first launch runs here in its
// own process; a later one hands its arguments over D-Bus and exits before
// it starts an engine, and they arrive here in the running instance.
static gint my_application_command_line(GApplication* application,
                                        GApplicationCommandLine* command_line) {
  MyApplication* self = MY_APPLICATION(application);
  gint argc = 0;
  g_auto(GStrv) argv =
      g_application_command_line_get_arguments(command_line, &argc);
  g_autoptr(GPtrArray) arguments = g_ptr_array_new_with_free_func(g_free);
  for (gint i = 1; i < argc; i++) {
    // Paths are relative to the launching process's folder; options and
    // links such as magnet: stay as they are.
    g_autofree gchar* scheme = g_uri_parse_scheme(argv[i]);
    if (argv[i][0] == '-' || (scheme != nullptr && strlen(scheme) > 1 &&
                              g_strcmp0(scheme, "file") != 0)) {
      g_ptr_array_add(arguments, g_strdup(argv[i]));
      continue;
    }
    g_autoptr(GFile) file =
        g_application_command_line_create_file_for_arg(command_line, argv[i]);
    gchar* path = g_file_get_path(file);
    g_ptr_array_add(arguments, path != nullptr ? path : g_strdup(argv[i]));
  }
  g_ptr_array_add(arguments, nullptr);
  gchar** list = reinterpret_cast<gchar**>(arguments->pdata);

  if (self->window == nullptr) {
    create_window(self, list);
    return 0;
  }
  // A start at login while Peercat runs already changes nothing.
  if (has_minimized_flag(list)) {
    return 0;
  }
  g_ptr_array_add(self->pending_launches, g_strdupv(list));
  deliver_launches(self);
  gtk_window_present(self->window);
  return 0;
}

// Implements GApplication::activate, which a desktop launch without a
// command line asks for.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  if (self->window != nullptr) {
    gtk_window_present(self->window);
  }
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_object(&self->system_channel);
  g_clear_pointer(&self->pending_launches, g_ptr_array_unref);
  g_clear_handle_id(&self->held_state_timeout, g_source_remove);
  g_clear_pointer(&self->held_state, gdk_event_free);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->command_line = my_application_command_line;
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->pending_launches =
      g_ptr_array_new_with_free_func(reinterpret_cast<GDestroyNotify>(g_strfreev));
}

MyApplication* my_application_new() {
  // Desktops match the running program to its desktop entry by this name.
  g_set_prgname(APPLICATION_ID);
  // Trays show this name; without it nativeapi names the app for itself.
  g_set_application_name("Peercat");

  // Without a session bus GApplication runs every launch on its own.
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_HANDLES_COMMAND_LINE,
                                     nullptr));
}
