#include "system_paste.h"

#include <UIAutomationClient.h>
#include <wrl/client.h>
#include <future>
#include <thread>

#include "utils.h"

namespace {
constexpr int kPasteHotkey = 0x5741;
constexpr UINT_PTR kHotkeyTimeout = 0x5742;

std::wstring WindowTitle(HWND window) {
  wchar_t text[1024]{};
  const int count = GetWindowTextW(window, text, 1024);
  if (count <= 0 || count == 1023) return {};
  return text;
}

bool OpenForWallet(HWND wallet) {
  for (int attempt = 0; attempt < 10; ++attempt) {
    if (OpenClipboard(wallet)) return true;
    Sleep(10);
  }
  return false;
}

bool Put(UINT format, const void* bytes, size_t count) {
  HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, count);
  if (!memory) return false;
  void* data = GlobalLock(memory);
  if (data) {
    memcpy(data, bytes, count);
    GlobalUnlock(memory);
    if (SetClipboardData(format, memory)) return true;
    if (void* unused = GlobalLock(memory)) {
      SecureZeroMemory(unused, count);
      GlobalUnlock(memory);
    }
  }
  GlobalFree(memory);
  return false;
}

bool KeysReleased() {
  for (int key : {VK_CONTROL, VK_MENU, VK_SHIFT, VK_LWIN, VK_RWIN, VK_F8}) {
    if (GetAsyncKeyState(key) & 0x8000) return false;
  }
  return true;
}

bool SendShortcut(bool tab) {
  if (!KeysReleased()) return false;
  INPUT keys[4]{};
  UINT count = 0;
  auto add = [&](WORD key, DWORD flags) {
    INPUT& input = keys[count++];
    input.type = INPUT_KEYBOARD;
    input.ki.wVk = key;
    input.ki.dwFlags = flags;
  };
  if (!tab) add(VK_CONTROL, 0);
  add(tab ? VK_TAB : 'V', 0);
  add(tab ? VK_TAB : 'V', KEYEVENTF_KEYUP);
  if (!tab) add(VK_CONTROL, KEYEVENTF_KEYUP);
  return SendInput(count, keys, sizeof(INPUT)) == count;
}

// Never read another program's field contents. Only query whether Windows
// identifies the focused control as a password field after Tab.
bool FocusIsPassword(HWND window) {
  using Microsoft::WRL::ComPtr;
  if (GetForegroundWindow() != window) return false;
  if (FAILED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) return false;
  BOOL password = FALSE;
  {
    ComPtr<IUIAutomation> automation;
    ComPtr<IUIAutomationElement> field;
    if (SUCCEEDED(CoCreateInstance(__uuidof(CUIAutomation), nullptr,
                                   CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&automation))) &&
        SUCCEEDED(automation->GetFocusedElement(&field)) && field) {
      BOOL focused = FALSE;
      if (FAILED(field->get_CurrentIsPassword(&password)) ||
          FAILED(field->get_CurrentHasKeyboardFocus(&focused)) || !focused) {
        password = FALSE;
      }
    }
  }
  CoUninitialize();
  return password && GetForegroundWindow() == window;
}

bool PasswordField(HWND window) {
  // UI Automation must run outside the Flutter window's STA. Bound the
  // wait for an unresponsive provider. The worker only receives an HWND.
  std::packaged_task<bool()> query([window] { return FocusIsPassword(window); });
  auto result = query.get_future();
  std::thread(std::move(query)).detach();
  return result.wait_for(std::chrono::milliseconds(1500)) ==
             std::future_status::ready && result.get();
}
}  // namespace

SystemPaste::SystemPaste(HWND wallet, flutter::BinaryMessenger* messenger)
    : wallet_(wallet),
      channel_(messenger, "com.steppefort.walletwally/paste",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    Handle(call, std::move(result));
  });
}

SystemPaste::~SystemPaste() {
  channel_.SetMethodCallHandler(nullptr);
  Finish();
}

void SystemPaste::ActivatedFrom(HWND previous) {
  previous_ = previous;
  target_ = nullptr;
}

bool SystemPaste::Capture(HWND window) {
  target_ = nullptr;
  if (!window || !GetWindowThreadProcessId(window, &pid_) ||
      pid_ == GetCurrentProcessId()) return false;
  title_ = WindowTitle(window);
  if (title_.empty()) return false;
  target_ = window;
  deadline_ = GetTickCount64() + 30000;
  return SameTarget();
}

void SystemPaste::EndHotkey(bool triggered) {
  if (!waiting_) return;
  KillTimer(wallet_, kHotkeyTimeout);
  UnregisterHotKey(wallet_, kPasteHotkey);
  auto result = std::move(waiting_);
  result->Success(Value(triggered));
}

bool SystemPaste::OnMessage(UINT message, WPARAM wparam) {
  if (!waiting_) return false;
  if (message == WM_TIMER && wparam == kHotkeyTimeout) {
    EndHotkey(false);
    return true;
  }
  if (message != WM_HOTKEY || wparam != kPasteHotkey) return false;
  // The user explicitly chose the foreground window with the shortcut.
  // Do not change focus or open the clipboard while waiting for it.
  hotkey_target_ = GetTickCount64() < deadline_ && Capture(GetForegroundWindow());
  EndHotkey(hotkey_target_);
  return true;
}

bool SystemPaste::SameTarget() const {
  DWORD current = 0;
  return target_ && GetTickCount64() < deadline_ &&
         GetWindowThreadProcessId(target_, &current) && current == pid_ &&
         IsWindowVisible(target_) && !IsIconic(target_) &&
         WindowTitle(target_) == title_;
}

bool SystemPaste::Ready() const {
  GUITHREADINFO gui{};
  gui.cbSize = sizeof(gui);
  return SameTarget() && GetForegroundWindow() == target_ &&
         GetGUIThreadInfo(0, &gui) && gui.hwndActive == target_ && gui.hwndFocus &&
         (!sequence_ || (GetClipboardOwner() == wallet_ &&
                         GetClipboardSequenceNumber() == sequence_));
}

bool SystemPaste::WriteClipboard(const std::string& value, DWORD& sequence, bool manual) {
  const UINT exclude = RegisterClipboardFormatW(
      L"ExcludeClipboardContentFromMonitorProcessing");
  if (!exclude || value.empty() || value.size() > INT_MAX ||
      value.find('\0') != std::string::npos) return false;
  const int size = static_cast<int>(value.size());
  const int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                         value.data(), size, nullptr, 0);
  if (length <= 0 || !OpenForWallet(wallet_)) return false;
  const DWORD flag = 1;
  bool written = false;
  const bool ready = manual ? GetForegroundWindow() == wallet_ : Ready();
  if (ready && EmptyClipboard() && Put(exclude, &flag, sizeof(flag))) {
    std::wstring text(length, L'\0');
    if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
                            size, text.data(), length) == length) {
      written = Put(CF_UNICODETEXT, text.c_str(), (text.size() + 1) * sizeof(wchar_t));
    }
    SecureZeroMemory(text.data(), text.size() * sizeof(wchar_t));
    sequence = GetClipboardSequenceNumber();
    if (!sequence) {
      EmptyClipboard();
      written = false;
    }
  }
  CloseClipboard();
  // Windows may finalize additional text formats when the clipboard closes.
  // Compare subsequent changes against the published sequence.
  if (written && GetClipboardOwner() == wallet_) {
    const DWORD published = GetClipboardSequenceNumber();
    if (published) sequence = published;
  }
  return written;
}

bool SystemPaste::Finish() {
  EndHotkey(false);
  hotkey_target_ = false;
  target_ = nullptr;
  title_.clear();
  const bool cleared = ClearOwned(sequence_);
  if (cleared) sequence_ = 0;
  return cleared;
}

bool SystemPaste::ClearOwned(DWORD sequence) {
  if (!sequence) return true;
  if (!OpenForWallet(wallet_)) return false;
  const bool owned = GetClipboardOwner() == wallet_ &&
                     GetClipboardSequenceNumber() == sequence;
  const bool cleared = !owned || EmptyClipboard();
  CloseClipboard();
  return cleared;
}

void SystemPaste::Handle(const flutter::MethodCall<Value>& call,
                         std::unique_ptr<flutter::MethodResult<Value>> result) {
  const auto& method = call.method_name();
  if (method == "copy") {
    const auto* text = call.arguments()
        ? std::get_if<std::string>(call.arguments()) : nullptr;
    DWORD sequence = 0;
    if (!text || !WriteClipboard(*text, sequence, true)) {
      result->Error("copy");
    } else {
      result->Success(Value(static_cast<int64_t>(sequence)));
    }
    return;
  }
  if (method == "clearCopy") {
    const auto* token = call.arguments();
    if (!token || (!std::holds_alternative<int32_t>(*token) &&
                   !std::holds_alternative<int64_t>(*token))) {
      result->Error("sequence");
      return;
    }
    result->Success(Value(ClearOwned(static_cast<DWORD>(token->LongValue()))));
    return;
  }
  if (method == "prepare") {
    if (!Finish() || GetForegroundWindow() != wallet_) {
      result->Error("target");
      return;
    }
    if (!Capture(previous_)) {
      result->Success(Value(std::string()));
      return;
    }
    // Include the process file name separately from the page-controlled title.
    HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid_);
    wchar_t image[MAX_PATH]{};
    DWORD length = MAX_PATH;
    if (process && QueryFullProcessImageNameW(process, 0, image, &length)) {
      const auto* slash = wcsrchr(image, L'\\');
      const std::wstring name = slash ? slash + 1 : image;
      CloseHandle(process);
      result->Success(Value(Utf8FromUtf16((name + L"\n" + title_).c_str())));
    } else {
      if (process) CloseHandle(process);
      target_ = nullptr;
      result->Success(Value(std::string()));
    }
    return;
  }
  bool ok = false;
  if (method == "waitForHotkey") {
    if (waiting_ || GetForegroundWindow() != wallet_ ||
        !RegisterHotKey(wallet_, kPasteHotkey, MOD_CONTROL | MOD_SHIFT | MOD_NOREPEAT, VK_F8)) {
      result->Error("hotkey");
      return;
    }
    waiting_ = std::move(result);
    deadline_ = GetTickCount64() + 30000;
    if (!SetTimer(wallet_, kHotkeyTimeout, 30000, nullptr)) EndHotkey(false);
    return;
  } else if (method == "activate") {
    EndHotkey(false);
    ok = SameTarget() && (hotkey_target_
        ? GetForegroundWindow() == target_
        : GetForegroundWindow() == wallet_ && SetForegroundWindow(target_));
    deadline_ = GetTickCount64() + 5000;
  } else if (method == "ready") {
    result->Success(Value(Ready() && KeysReleased()));
    return;
  } else if (method == "finish") {
    ok = Finish();
  } else if (method == "tab") {
    ok = sequence_ && Ready() && SendShortcut(true);
  } else if (method == "login" || method == "password" || method == "pairPassword") {
    if (method == "pairPassword" &&
        (!sequence_ || !Ready() || !PasswordField(target_))) {
      result->Error("field");
      return;
    }
    const auto* text = call.arguments()
        ? std::get_if<std::string>(call.arguments()) : nullptr;
    ok = text && Ready() && WriteClipboard(*text, sequence_, false) && Ready() && SendShortcut(false);
  } else {
    result->NotImplemented();
    return;
  }
  if (ok) {
    result->Success();
  } else {
    result->Error("stopped");
  }
}
