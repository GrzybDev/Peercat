#ifndef RUNNER_WIN32_WINDOW_H_
#define RUNNER_WIN32_WINDOW_H_

#include <windows.h>

#include <functional>
#include <memory>
#include <string>

// A high-DPI-aware top-level window for subclasses to fill. The app draws its
// own title bar, so the client area has no system title bar above it.
class Win32Window {
 public:
  struct Point {
    unsigned int x;
    unsigned int y;
    Point(unsigned int x, unsigned int y) : x(x), y(y) {}
  };

  struct Size {
    unsigned int width;
    unsigned int height;
    Size(unsigned int width, unsigned int height)
        : width(width), height(height) {}
  };

  // The window class, unique to Peercat, by which a later launch finds the
  // running instance.
  static constexpr wchar_t kClassName[] = L"dev.grzyb.peercat.MainWindow";

  Win32Window();
  virtual ~Win32Window();

  // Creates the window with |title|, hidden until |Show|, on the monitor
  // nearest |origin|; |origin| and |size| are logical pixels, scaled for that
  // monitor. Returns whether the window was created.
  bool Create(const std::wstring& title, const Point& origin, const Size& size);

  // Shows the window. Returns whether it was already visible, as ShowWindow
  // does.
  bool Show();

  // Destroys the window.
  void Destroy();

  // Inserts |content| into the window tree.
  void SetChildContent(HWND content);

  // Sets whether closing this window quits the application.
  void SetQuitOnClose(bool quit_on_close);

  // Returns the bounds of the client area.
  RECT GetClientArea();

  // Gives the content the client area, or shrinks it to 0x0, which tells the
  // engine that the app is hidden.
  void SetContentVisible(bool visible);

 protected:
  // Handles the window's messages; subclasses extend it.
  virtual LRESULT MessageHandler(HWND window,
                                 UINT const message,
                                 WPARAM const wparam,
                                 LPARAM const lparam) noexcept;

  // Sets up a subclass's part of the window after |Create|; false fails it.
  virtual bool OnCreate();

  // Releases a subclass's part of the window in |Destroy|.
  virtual void OnDestroy();

 private:
  friend class WindowClassRegistrar;

  // The window procedure: it links the window to its object on WM_NCCREATE,
  // with DPI scaling of the non-client area, and passes every later message to
  // MessageHandler.
  static LRESULT CALLBACK WndProc(HWND const window,
                                  UINT const message,
                                  WPARAM const wparam,
                                  LPARAM const lparam) noexcept;

  static Win32Window* GetThisFromHandle(HWND const window) noexcept;

  // Gives the frame of |window| the system's light or dark theme.
  static void UpdateTheme(HWND const window);

  bool quit_on_close_ = false;
  HWND window_handle_ = nullptr;
  HWND child_content_ = nullptr;
};

#endif  // RUNNER_WIN32_WINDOW_H_
