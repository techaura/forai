#pragma once

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

class SystemPaste {
 public:
  SystemPaste(HWND wallet, flutter::BinaryMessenger* messenger);
  ~SystemPaste();
  void ActivatedFrom(HWND previous);
  bool OnMessage(UINT message, WPARAM wparam);

 private:
  using Value = flutter::EncodableValue;
  void Handle(const flutter::MethodCall<Value>& call,
              std::unique_ptr<flutter::MethodResult<Value>> result);
  bool SameTarget() const;
  bool Ready() const;
  bool WriteClipboard(const std::string& value, DWORD& sequence, bool manual);
  bool ClearOwned(DWORD sequence);
  bool Finish();
  void EndHotkey(bool triggered);
  bool Capture(HWND window);

  HWND wallet_;
  HWND previous_ = nullptr;
  HWND target_ = nullptr;
  DWORD pid_ = 0;
  DWORD sequence_ = 0;
  ULONGLONG deadline_ = 0;
  std::wstring title_;
  bool hotkey_target_ = false;
  std::unique_ptr<flutter::MethodResult<Value>> waiting_;
  flutter::MethodChannel<Value> channel_;
};
