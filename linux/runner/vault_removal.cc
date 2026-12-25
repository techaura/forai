#include "vault_removal.h"

#include <fcntl.h>
#include <sys/random.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cstring>

namespace {
bool remove_copy(int directory, int fd, const char* name, const guint8* digest) {
  struct stat original {};
  if (fstat(fd, &original) || !S_ISREG(original.st_mode) || original.st_nlink != 1) {
    return false;
  }
  guint8 block[65536];
  g_autoptr(GChecksum) hash = g_checksum_new(G_CHECKSUM_SHA256);
  for (;;) {
    const auto count = read(fd, block, sizeof(block));
    if (count < 0) return false;
    if (count == 0) break;
    g_checksum_update(hash, block, count);
  }
  guint8 actual[32];
  gsize size = sizeof(actual);
  g_checksum_get_digest(hash, actual, &size);
  if (memcmp(actual, digest, size) != 0) return false;

  for (off_t pos = 0; pos < original.st_size;) {
    const auto n = std::min<off_t>(sizeof(block), original.st_size - pos);
    const auto generated = getrandom(block, n, 0);
    if (generated <= 0) return false;
    const auto written = pwrite(fd, block, generated, pos);
    if (written <= 0) return false;
    pos += written;
  }
  struct stat now {};
  return fsync(fd) == 0 &&
         fstatat(directory, name, &now, AT_SYMLINK_NOFOLLOW) == 0 &&
         original.st_ino == now.st_ino && original.st_dev == now.st_dev &&
         unlinkat(directory, name, 0) == 0 && fsync(directory) == 0;
}

bool remove_local(FlValue* args) {
  if (!args || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) return false;
  auto* file = fl_value_lookup_string(args, "name");
  auto* hash = fl_value_lookup_string(args, "digest");
  if (!file || fl_value_get_type(file) != FL_VALUE_TYPE_STRING ||
      !hash || fl_value_get_type(hash) != FL_VALUE_TYPE_UINT8_LIST ||
      fl_value_get_length(hash) != 32) return false;
  const char* name = fl_value_get_string(file);
  if (strcmp(name, "vault.kwvault") && strcmp(name, "vault.kwvault.tmp") &&
      strcmp(name, "vault.kwvault.bak")) return false;
  g_autofree char* path = g_build_filename(g_get_user_data_dir(), APPLICATION_ID, nullptr);
  const int dir = open(path, O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_RDONLY);
  if (dir < 0) return false;
  const int fd = openat(dir, name, O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
  const bool ok = fd >= 0 && remove_copy(dir, fd, name, fl_value_get_uint8_list(hash));
  if (fd >= 0) close(fd);
  close(dir);
  return ok;
}

void on_method(FlMethodChannel*, FlMethodCall* call, gpointer) {
  if (strcmp(fl_method_call_get_name(call), "removeLocalCopy") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  g_autoptr(FlValue) result = fl_value_new_bool(remove_local(fl_method_call_get_args(call)));
  fl_method_call_respond_success(call, result, nullptr);
}
}  // namespace

void register_vault_removal(FlBinaryMessenger* messenger) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      messenger, "com.steppefort.walletwally/session", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, on_method, nullptr, nullptr);
}
