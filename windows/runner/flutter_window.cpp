#include "flutter_window.h"

#include <commdlg.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shlobj.h>
#include <objbase.h>
#include <shellapi.h>

#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

// UTF-8 -> 宽字符。
std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int size = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                 static_cast<int>(utf8.size()), nullptr, 0);
  std::wstring out(size, 0);
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                      static_cast<int>(utf8.size()), out.data(), size);
  return out;
}

// 宽字符 -> UTF-8，交给 Dart 侧使用。
std::string ToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  int size = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                 static_cast<int>(wide.size()), nullptr, 0,
                                 nullptr, nullptr);
  std::string out(size, 0);
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                      static_cast<int>(wide.size()), out.data(), size, nullptr,
                      nullptr);
  return out;
}

// 弹出系统文件选择框，支持多选。取消时返回空。
std::vector<std::string> ShowOpenFilesDialog(HWND owner) {
  const int kBufferChars = 65536;
  std::vector<wchar_t> buffer(kBufferChars, 0);

  OPENFILENAMEW ofn = {};
  ofn.lStructSize = sizeof(ofn);
  ofn.hwndOwner = owner;
  ofn.lpstrFilter =
      L"所有文件\0*.*\0文本文件\0*.txt\0Word 文档\0*.doc;*.docx\0\0";
  ofn.lpstrFile = buffer.data();
  ofn.nMaxFile = kBufferChars;
  ofn.lpstrTitle = L"选择要导入的文件";
  ofn.Flags = OFN_EXPLORER | OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST |
              OFN_ALLOWMULTISELECT | OFN_NOCHANGEDIR;

  if (!GetOpenFileNameW(&ofn)) return {};

  // 多选时缓冲区格式：目录\0文件1\0文件2\0\0
  std::wstring dir(buffer.data());
  const wchar_t* p = buffer.data() + dir.size() + 1;
  std::vector<std::string> paths;
  if (*p == L'\0') {
    paths.push_back(ToUtf8(dir));
  } else {
    while (*p != L'\0') {
      std::wstring name(p);
      paths.push_back(ToUtf8(dir + L"\\" + name));
      p += name.size() + 1;
    }
  }
  return paths;
}

// 读取一次拖放事件里的文件路径。
std::vector<std::string> ReadDroppedFiles(HDROP drop) {
  std::vector<std::string> paths;
  UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
  for (UINT i = 0; i < count; i++) {
    UINT length = DragQueryFileW(drop, i, nullptr, 0);
    std::vector<wchar_t> name(length + 1, 0);
    if (DragQueryFileW(drop, i, name.data(), length + 1) > 0) {
      paths.push_back(ToUtf8(std::wstring(name.data())));
    }
  }
  return paths;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // 导入用的通道：原生文件选择框 + 接收系统拖放。
  import_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "universal_writer/import",
          &flutter::StandardMethodCodec::GetInstance());
  import_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "pickFiles") {
          auto paths = ShowOpenFilesDialog(GetHandle());
          flutter::EncodableList list;
          for (const auto& path : paths) {
            list.push_back(flutter::EncodableValue(path));
          }
          result->Success(flutter::EncodableValue(list));
        } else if (call.method_name() == "pickFolder") {
          // 选一个文件夹（用来更换数据存放位置）
          BROWSEINFOW browse = {};
          browse.lpszTitle = L"选择数据存放文件夹";
          browse.ulFlags = BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE;
          LPITEMIDLIST id_list = SHBrowseForFolderW(&browse);
          std::string picked;
          if (id_list != nullptr) {
            wchar_t buffer[MAX_PATH] = {0};
            if (SHGetPathFromIDListW(id_list, buffer)) {
              picked = ToUtf8(buffer);
            }
            CoTaskMemFree(id_list);
          }
          result->Success(flutter::EncodableValue(picked));
        } else if (call.method_name() == "toggleFullscreen") {
          // 全屏：去掉窗口边框并铺满当前显示器；再按一次恢复原样
          HWND hwnd = GetHandle();
          static LONG_PTR saved_style = 0;
          static WINDOWPLACEMENT saved_placement = { sizeof(WINDOWPLACEMENT) };
          const bool is_fullscreen = saved_style != 0;
          if (!is_fullscreen) {
            saved_style = GetWindowLongPtr(hwnd, GWL_STYLE);
            GetWindowPlacement(hwnd, &saved_placement);
            MONITORINFO mi = { sizeof(MONITORINFO) };
            if (GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &mi)) {
              SetWindowLongPtr(hwnd, GWL_STYLE, saved_style & ~WS_OVERLAPPEDWINDOW);
              SetWindowPos(hwnd, HWND_TOP, mi.rcMonitor.left, mi.rcMonitor.top,
                           mi.rcMonitor.right - mi.rcMonitor.left,
                           mi.rcMonitor.bottom - mi.rcMonitor.top,
                           SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
            }
          } else {
            SetWindowLongPtr(hwnd, GWL_STYLE, saved_style);
            SetWindowPlacement(hwnd, &saved_placement);
            SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                         SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                             SWP_FRAMECHANGED);
            saved_style = 0;
          }
          result->Success(flutter::EncodableValue(saved_style != 0));
        } else if (call.method_name() == "openPath") {
          // 用系统默认程序打开文件（资源管理器双击等价行为）
          std::string path;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("path"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                path = *value;
              }
            }
          }
          if (path.empty()) {
            result->Error("bad_args", "path is empty");
            return;
          }
          auto wide = Utf8ToWide(path);
          HINSTANCE code = ShellExecuteW(nullptr, L"open", wide.c_str(),
                                         nullptr, nullptr, SW_SHOWNORMAL);
          if (reinterpret_cast<INT_PTR>(code) <= 32) {
            result->Error("open_failed", "ShellExecute failed");
          } else {
            result->Success();
          }
        } else {
          result->NotImplemented();
        }
      });

  // 允许把文件从资源管理器拖进窗口。
  DragAcceptFiles(GetHandle(), TRUE);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }
  if (import_channel_) {
    import_channel_->SetMethodCallHandler(nullptr);
    import_channel_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_DROPFILES: {
      auto drop = reinterpret_cast<HDROP>(wparam);
      auto paths = ReadDroppedFiles(drop);
      DragFinish(drop);
      if (import_channel_ && !paths.empty()) {
        flutter::EncodableList list;
        for (const auto& path : paths) {
          list.push_back(flutter::EncodableValue(path));
        }
        import_channel_->InvokeMethod(
            "filesDropped",
            std::make_unique<flutter::EncodableValue>(
                flutter::EncodableValue(list)));
      }
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
