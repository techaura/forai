#include <windows.h>
#include <bcrypt.h>
#include <sddl.h>
#include <shlobj.h>
#include <softpub.h>
#include <wintrust.h>

#include <array>
#include <filesystem>
#include <memory>
#include <string>
#include <vector>

namespace {
namespace fs = std::filesystem;
using Digest = std::array<BYTE, 32>;
struct Entry {
  WORD id;
  const wchar_t* name;
  Digest digest;
  Digest dll_signer{};
};
#include "payload.h"

struct Failure {
  int code;
  const wchar_t* message;
};

struct Close {
  void operator()(HANDLE h) const {
    if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
  }
};
using Handle = std::unique_ptr<void, Close>;

Digest Hash(const BYTE* data, DWORD size) {
  Digest result{};
  if (BCryptHash(BCRYPT_SHA256_ALG_HANDLE, nullptr, 0,
                 const_cast<BYTE*>(data), size, result.data(),
                 static_cast<ULONG>(result.size())) != 0) {
    throw Failure{2, L"SHA-256 verification failed."};
  }
  return result;
}

// WinVerifyTrust checks the PE digest, including all resources. Pin the
// actual signer from that verification, not just a certificate in the file.
void VerifyPublisher(const fs::path& path, const Digest& expected) {
  WINTRUST_FILE_INFO file{};
  file.cbStruct = sizeof(file);
  file.pcwszFilePath = path.c_str();
  WINTRUST_DATA trust{};
  trust.cbStruct = sizeof(trust);
  trust.dwUIChoice = WTD_UI_NONE;
  trust.fdwRevocationChecks = WTD_REVOKE_NONE;
  trust.dwUnionChoice = WTD_CHOICE_FILE;
  trust.pFile = &file;
  trust.dwStateAction = WTD_STATEACTION_VERIFY;
  trust.dwProvFlags = WTD_CACHE_ONLY_URL_RETRIEVAL | WTD_DISABLE_MD2_MD4;
  GUID policy = WINTRUST_ACTION_GENERIC_VERIFY_V2;
  const auto window = reinterpret_cast<HWND>(INVALID_HANDLE_VALUE);
  const LONG status = WinVerifyTrust(window, &policy, &trust);
  bool valid = false;
  if (status == ERROR_SUCCESS ||
      (kTestCertificate && expected == kPublisher && status == CERT_E_UNTRUSTEDROOT)) {
    auto provider = WTHelperProvDataFromStateData(trust.hWVTStateData);
    auto signer = provider ? WTHelperGetProvSignerFromChain(provider, 0, FALSE, 0)
                           : nullptr;
    auto leaf = signer ? WTHelperGetProvCertFromChain(signer, 0) : nullptr;
    if (leaf && leaf->pCert) {
      auto cert = leaf->pCert;
      valid = Hash(cert->pbCertEncoded, cert->cbCertEncoded) == expected;
    }
  }
  trust.dwStateAction = WTD_STATEACTION_CLOSE;
  WinVerifyTrust(window, &policy, &trust);
  if (!valid) throw Failure{3, L"Invalid WalletWally signature or publisher."};
}

constexpr Failure kStorage{4, L"Cannot create a private local application directory."};

fs::path CreatePrivateDirectory() {
  PWSTR local = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local))) {
    throw kStorage;
  }
  const fs::path parent(local);
  CoTaskMemFree(local);
  GUID guid{};
  wchar_t name[40]{};
  if (FAILED(CoCreateGuid(&guid)) || !StringFromGUID2(guid, name, 40)) {
    throw kStorage;
  }
  const auto root = parent / (std::wstring(L"WalletWally-") + name);

  // Protected DACL, inherited by children. Use the actual user SID, even
  // if the process has an administrators group as its default owner.
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) throw kStorage;
  Handle user(token);
  DWORD size = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  std::vector<BYTE> buffer(size);
  if (!GetTokenInformation(token, TokenUser, buffer.data(), size, &size)) {
    throw kStorage;
  }
  LPWSTR sid = nullptr;
  if (!ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(buffer.data())->User.Sid,
                             &sid)) throw kStorage;
  const auto acl = std::wstring(L"D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;") + sid + L")";
  LocalFree(sid);
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
          acl.c_str(), SDDL_REVISION_1, &descriptor, nullptr)) throw kStorage;
  SECURITY_ATTRIBUTES attributes{sizeof(SECURITY_ATTRIBUTES), descriptor, FALSE};
  const BOOL created = CreateDirectoryW(root.c_str(), &attributes);
  LocalFree(descriptor);
  if (!created) throw kStorage;
  return root;
}

struct Workspace {
  fs::path root = CreatePrivateDirectory();
  std::vector<Handle> locks;

  void LockRoot() {
    Handle dir(CreateFileW(root.c_str(), FILE_READ_ATTRIBUTES,
                           FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                           OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS |
                           FILE_FLAG_OPEN_REPARSE_POINT, nullptr));
    BY_HANDLE_FILE_INFORMATION info{};
    if (!GetFileInformationByHandle(dir.get(), &info) ||
        (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) throw kStorage;
    locks.push_back(std::move(dir));
  }

  ~Workspace() {
    locks.clear();
    std::error_code ec;
    fs::remove_all(root, ec);
  }

  void Extract(const Entry& entry) {
    constexpr Failure invalid{5, L"WalletWally package verification failed."};
    HRSRC resource = FindResourceW(nullptr, MAKEINTRESOURCEW(entry.id), RT_RCDATA);
    if (!resource) throw invalid;
    DWORD size = SizeofResource(nullptr, resource);
    const auto bytes = static_cast<const BYTE*>(
        LockResource(LoadResource(nullptr, resource)));
    if (!bytes || !size || Hash(bytes, size) != entry.digest) throw invalid;
    const auto path = root / entry.name;
    fs::create_directories(path.parent_path());
    {
      Handle file(CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
                              FILE_ATTRIBUTE_NORMAL, nullptr));
      DWORD written = 0;
      if (file.get() == INVALID_HANDLE_VALUE ||
          !WriteFile(file.get(), bytes, size, &written, nullptr) ||
          written != size) throw kStorage;
    }
    // Read back through the very handle held against writes and deletes
    // until the Flutter process exits.
    Handle file(CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr,
                            OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr));
    BY_HANDLE_FILE_INFORMATION info{};
    if (!GetFileInformationByHandle(file.get(), &info) ||
        (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) throw invalid;
    LARGE_INTEGER actual{};
    if (!GetFileSizeEx(file.get(), &actual) || actual.QuadPart != size) throw invalid;
    std::vector<BYTE> copy(size);
    DWORD read = 0;
    if (!ReadFile(file.get(), copy.data(), size, &read, nullptr) ||
        read != size || Hash(copy.data(), size) != entry.digest) throw invalid;
    if (_wcsicmp(path.extension().c_str(), L".dll") == 0) {
      VerifyPublisher(path, entry.dll_signer);
    }
    locks.push_back(std::move(file));
  }
};

int Run(const fs::path& launcher, bool verify_only, [[maybe_unused]] bool review_removal) {
  VerifyPublisher(launcher, kPublisher);
  Workspace workspace;
  workspace.LockRoot();
  for (const auto& entry : kEntries) workspace.Extract(entry);
  const auto runner = workspace.root / L"WalletWally.runtime.exe";
  VerifyPublisher(runner, kPublisher);
  if (verify_only) return 0;

  std::wstring args = L"\"" + runner.wstring() + L"\" ";
#ifdef WALLET_INSTALLED
  args += L"--installed";
  if (review_removal) args += L" --review-vault-removal";
#else
  args += L"\"" + launcher.wstring() + L"\"";
#endif
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION info{};
  if (!CreateProcessW(runner.c_str(), args.data(), nullptr, nullptr, FALSE, 0,
                      nullptr, workspace.root.c_str(), &startup, &info)) {
    throw Failure{6, L"Cannot start the verified WalletWally application."};
  }
  CloseHandle(info.hThread);
  Handle process(info.hProcess);
  DWORD exit_code = 1;
  if (WaitForSingleObject(process.get(), INFINITE) != WAIT_OBJECT_0 ||
      !GetExitCodeProcess(process.get(), &exit_code)) return 1;
  return static_cast<int>(exit_code);
}
}  // namespace

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR command, int) {
  if (!SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32)) return 1;
  const bool verify_only = wcscmp(command, L"--verify-only") == 0;
  Failure error{1, L"WalletWally could not start safely."};
  try {
    wchar_t path[32768]{};
    const DWORD length = GetModuleFileNameW(nullptr, path, 32768);
    if (!length || length >= 32768) throw error;
    return Run(path, verify_only, wcscmp(command, L"--review-vault-removal") == 0);
  } catch (const Failure& failure) {
    error = failure;
  } catch (...) {
    error = kStorage;
  }
  if (!verify_only) MessageBoxW(nullptr, error.message, L"WalletWally", MB_ICONERROR);
  return error.code;
}
