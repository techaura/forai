#include "flutter_window.h"

#include <optional>
#include <commdlg.h>
#include <wtsapi32.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {
using Value = flutter::EncodableValue;

std::wstring ExportOption(const flutter::EncodableMap& args, const char* key) {
  const auto it = args.find(Value(key));
  if (it == args.end()) return {};
  const auto* text = std::get_if<std::string>(&it->second);
  if (!text || text->empty() || text->find('\0') != std::string::npos) return {};
  int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text->c_str(),
                                 -1, nullptr, 0);
  if (size <= 1) return {};
  std::wstring out(size, L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text->c_str(), -1,
                      out.data(), size);
  out.pop_back();
  return out;
}

void ChooseExport(HWND owner, const flutter::MethodCall<Value>& call,
                  std::unique_ptr<flutter::MethodResult<Value>> result) {
  if (call.method_name() != "chooseExport") return result->NotImplemented();
  const auto* args = call.arguments()
      ? std::get_if<flutter::EncodableMap>(call.arguments()) : nullptr;
  if (!args) return result->Error("arguments");
  auto name = ExportOption(*args, "name");
  const auto title = ExportOption(*args, "title");
  const auto extension = ExportOption(*args, "extension");
  if (name.empty() || name.size() >= 32768 ||
      name.find_first_of(L"\\/:") != std::wstring::npos) {
    name = L"export";
  }
  name.resize(32768, L'\0');
  OPENFILENAMEW dialog{};
  dialog.lStructSize = sizeof(dialog);
  dialog.hwndOwner = owner;
  dialog.lpstrTitle = title.c_str();
  dialog.lpstrFile = name.data();
  dialog.nMaxFile = static_cast<DWORD>(name.size());
  dialog.lpstrDefExt = extension.empty() ? nullptr : extension.c_str();
  dialog.Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR |
                 OFN_EXPLORER | OFN_DONTADDTORECENT;
  if (GetSaveFileNameW(&dialog)) {
    result->Success(Value(Utf8FromUtf16(name.c_str())));
  } else if (CommDlgExtendedError()) {
    result->Error("picker");
  } else {
    result->Success();
  }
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
  session_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(),
      "com.steppefort.walletwally/session",
      &flutter::StandardMethodCodec::GetInstance());
  session_->SetMethodCallHandler([owner = GetHandle()](const auto& call, auto result) {
    ChooseExport(owner, call, std::move(result));
  });
  wts_registered_ = WTSRegisterSessionNotification(
      GetHandle(), NOTIFY_FOR_THIS_SESSION) != FALSE;
  paste_ = std::make_unique<SystemPaste>(
      GetHandle(), flutter_controller_->engine()->messenger());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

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
  if (wts_registered_) {
    WTSUnRegisterSessionNotification(GetHandle());
    wts_registered_ = false;
  }
  if (session_) session_->SetMethodCallHandler(nullptr);
  session_.reset();
  paste_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (session_ &&
      ((message == WM_WTSSESSION_CHANGE &&
        (wparam == WTS_SESSION_LOCK || wparam == WTS_REMOTE_DISCONNECT ||
         wparam == WTS_CONSOLE_DISCONNECT)) ||
       (message == WM_POWERBROADCAST && wparam == PBT_APMSUSPEND))) {
    session_->InvokeMethod("lock", nullptr);
  }
  if (paste_ && paste_->OnMessage(message, wparam)) return 0;
  if (paste_ && message == WM_ACTIVATE && LOWORD(wparam) != WA_INACTIVE) {
    paste_->ActivatedFrom(reinterpret_cast<HWND>(lparam));
  }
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
