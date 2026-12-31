// `fs.saveText` and `fs.saveBytes` in C: a second file gets what the old one
// has besides its text, then the new text, and takes the old one's place.
export function fsSaveRuntime(): String {
  return `static Z___z_Result_void_String z_stage1_fs_save_failed(const char *step, int code) {
  char message[256];
  (void)snprintf(message, sizeof(message), "%s%s", step, strerror(code));
  return (Z___z_Result_void_String){ .tag = Z___z_Result_void_StringTag_failure, .payload = { .failure = z_stage1_string_from_cstring(message) } };
}

#if defined(_WIN32)
// Whether a refused swap may pass in a moment, as when a virus scanner reads the file.
static bool z_stage1_fs_swap_may_pass(DWORD code) {
  return code == ERROR_ACCESS_DENIED || code == ERROR_SHARING_VIOLATION || code == ERROR_UNABLE_TO_REMOVE_REPLACED
    || code == ERROR_UNABLE_TO_MOVE_REPLACEMENT || code == ERROR_UNABLE_TO_MOVE_REPLACEMENT_2;
}

static Z___z_Result_void_String z_stage1_fs_save_native(const Z_String *path, const char *data, size_t length) {
  wchar_t *target = z_stage1_fs_long_path(z_stage1_fs_full_path(path));
  if (target == NULL) return z_stage1_fs_save_failed("", ENOENT);
  const DWORD attributes = GetFileAttributesW(target);
  const bool there = attributes != INVALID_FILE_ATTRIBUTES;
  int code = there || GetLastError() == ERROR_FILE_NOT_FOUND ? 0 : z_stage1_fs_windows_error();
  if (there && (attributes & FILE_ATTRIBUTE_DIRECTORY) != 0) code = EISDIR;
  DWORD kept = FILE_ATTRIBUTE_NORMAL;
  SECURITY_ATTRIBUTES security;
  memset(&security, 0, sizeof(security));
  security.nLength = sizeof(security);
  if (code == 0 && there) {
    // Opened to write, which a read-only file refuses, and through a link to the file it names.
    HANDLE from = INVALID_HANDLE_VALUE;
    for (DWORD wait = 1; ; wait *= 2) {
      from = CreateFileW(target, GENERIC_WRITE | FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
      if (from != INVALID_HANDLE_VALUE || GetLastError() != ERROR_SHARING_VIOLATION || wait > 512) break;
      Sleep(wait);
    }
    if (from == INVALID_HANDLE_VALUE) code = z_stage1_fs_windows_error();
    else {
      BY_HANDLE_FILE_INFORMATION old;
      DWORD size = 0;
      (void)GetKernelObjectSecurity(from, DACL_SECURITY_INFORMATION, NULL, 0, &size);
      security.lpSecurityDescriptor = malloc(size > 0 ? size : 1);
      if (security.lpSecurityDescriptor == NULL) abort();
      if (!GetKernelObjectSecurity(from, DACL_SECURITY_INFORMATION, security.lpSecurityDescriptor, size, &size)
        || !GetFileInformationByHandle(from, &old)) code = z_stage1_fs_windows_error();
      else kept |= old.dwFileAttributes & (FILE_ATTRIBUTE_HIDDEN | FILE_ATTRIBUTE_SYSTEM | FILE_ATTRIBUTE_ENCRYPTED);
      if (code == 0 && (attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
        const DWORD room = GetFinalPathNameByHandleW(from, NULL, 0, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
        if (room == 0) code = z_stage1_fs_windows_error();
        else {
          free(target);
          target = (__typeof__(target))malloc(((size_t)room + 1) * sizeof(wchar_t));
          if (target == NULL) abort();
          if (GetFinalPathNameByHandleW(from, target, room + 1, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS) == 0) code = z_stage1_fs_windows_error();
        }
      }
      (void)CloseHandle(from);
    }
  }
  const char *step = "";
  wchar_t *made = NULL;
  HANDLE to = INVALID_HANDLE_VALUE;
  if (code == 0) {
    // A full path always has a folder.
    const size_t folder = (size_t)(wcsrchr(target, L'\\\\') - target) + 1;
    made = (__typeof__(made))malloc((folder + 48) * sizeof(wchar_t));
    if (made == NULL) abort();
    memcpy(made, target, folder * sizeof(wchar_t));
    for (unsigned number = 0; ; number += 1) {
      (void)_snwprintf(made + folder, 48, L".z-save-%lu-%u", (unsigned long)GetCurrentProcessId(), number);
      to = CreateFileW(made, GENERIC_WRITE, 0, there ? &security : NULL, CREATE_NEW, kept, NULL);
      if (to != INVALID_HANDLE_VALUE || GetLastError() != ERROR_FILE_EXISTS) break;
    }
    if (to == INVALID_HANDLE_VALUE) {
      code = z_stage1_fs_windows_error();
      if (there) step = "could not make a second file beside it: ";
    }
  }
  if (to != INVALID_HANDLE_VALUE) {
    while (code == 0 && length > 0) {
      DWORD wrote = 0;
      if (!WriteFile(to, data, length < 0x40000000 ? (DWORD)length : 0x40000000, &wrote, NULL)) code = z_stage1_fs_windows_error();
      data += wrote;
      length -= wrote;
    }
    if (code == 0 && !FlushFileBuffers(to)) code = z_stage1_fs_windows_error();
    if (!CloseHandle(to) && code == 0) code = z_stage1_fs_windows_error();
    bool lost = false;
    for (DWORD wait = 1; code == 0; wait *= 2) {
      const BOOL swapped = there && !lost
        ? ReplaceFileW(target, made, NULL, 0, NULL, NULL)
        : MoveFileExW(made, target, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
      if (swapped) break;
      const DWORD refusal = GetLastError();
      if (there && !lost && GetFileAttributesW(target) == INVALID_FILE_ATTRIBUTES) {
        // ReplaceFileW can fail with the old file already gone. The new one then only needs its name.
        lost = true;
        wait = 1;
      } else if (z_stage1_fs_swap_may_pass(refusal) && wait <= 512) Sleep(wait);
      else {
        SetLastError(refusal);
        code = z_stage1_fs_windows_error();
      }
    }
    // Then the new file is the only one left.
    if (code != 0 && lost) step = "the old file is gone and the new one is beside it, named .z-save-...: ";
    else if (code != 0) (void)DeleteFileW(made);
  }
  free(security.lpSecurityDescriptor);
  free(made);
  free(target);
  return code != 0 ? z_stage1_fs_save_failed(step, code) : (Z___z_Result_void_String){ .tag = Z___z_Result_void_StringTag_success };
}
#else
#if defined(__APPLE__) || defined(__linux__)
#if defined(__APPLE__)
#define Z_FS_LIST_TAGS(file, names, size) flistxattr(file, names, size, 0)
#define Z_FS_GET_TAG(file, name, value, size) fgetxattr(file, name, value, size, 0, 0)
#define Z_FS_SET_TAG(file, name, value, size) fsetxattr(file, name, value, size, 0, 0)
#else
#define Z_FS_LIST_TAGS(file, names, size) flistxattr(file, names, size)
#define Z_FS_GET_TAG(file, name, value, size) fgetxattr(file, name, value, size)
#define Z_FS_SET_TAG(file, name, value, size) fsetxattr(file, name, value, size, 0)
#endif

// Gives one open file the tags of another, on Linux its access rules too; returns an errno code.
static int z_stage1_fs_copy_tags(int from, int to) {
  const ssize_t size = Z_FS_LIST_TAGS(from, NULL, 0);
  if (size == 0 || (size < 0 && errno == ENOTSUP)) return 0;
  if (size < 0) return errno;
  char *names = (__typeof__(names))malloc((size_t)size);
  if (names == NULL) abort();
  const ssize_t listed = Z_FS_LIST_TAGS(from, names, (size_t)size);
  int code = listed < 0 ? errno : 0;
  for (const char *name = names; code == 0 && name < names + listed; name += strlen(name) + 1) {
#if defined(__linux__)
    // The others are labels that the system gives a new file itself.
    if (strncmp(name, "user.", 5) != 0 && strcmp(name, "system.posix_acl_access") != 0) continue;
#endif
    const ssize_t room = Z_FS_GET_TAG(from, name, NULL, 0);
    char *value = (__typeof__(value))malloc(room > 0 ? (size_t)room : 1);
    if (value == NULL) abort();
    const ssize_t length = room > 0 ? Z_FS_GET_TAG(from, name, value, (size_t)room) : room;
    if (length < 0 || Z_FS_SET_TAG(to, name, value, (size_t)length) != 0) code = errno;
#if defined(__APPLE__)
    // macOS keeps a few tags to itself, such as the one on a file in iCloud.
    if (code == EPERM) code = 0;
#endif
    free(value);
  }
  free(names);
  return code;
}
#endif

// Gives a new, empty file what the old one has besides its text; returns an errno code.
static int z_stage1_fs_keep_details(int from, int to, const struct stat *old) {
  struct stat made;
  if (fstat(to, &made) != 0) return errno;
  if ((made.st_uid != old->st_uid || made.st_gid != old->st_gid) && fchown(to, old->st_uid, old->st_gid) != 0) return errno;
  // A folder can have access rules for new files, which may let in people the old file keeps out.
#if defined(__APPLE__)
  acl_t rules = acl_get_fd(from);
  if (rules == NULL && errno != ENOENT && errno != ENOTSUP) return errno;
  acl_t inherited = acl_get_fd(to);
  if (rules == NULL && inherited != NULL) rules = acl_init(1);
  int code = rules != NULL && acl_set_fd(to, rules) != 0 ? errno : 0;
  if (rules != NULL) (void)acl_free(rules);
  if (inherited != NULL) (void)acl_free(inherited);
  if (code == 0) code = z_stage1_fs_copy_tags(from, to);
  if (code != 0) return code;
  const unsigned flags = old->st_flags & (UF_HIDDEN | UF_NODUMP);
  if (flags != 0 && fchflags(to, flags) != 0) return errno;
  // Some disks have no creation dates.
  struct attrlist created;
  memset(&created, 0, sizeof(created));
  created.bitmapcount = ATTR_BIT_MAP_COUNT;
  created.commonattr = ATTR_CMN_CRTIME;
  struct timespec date = old->st_birthtimespec;
  (void)fsetattrlist(to, &created, &date, sizeof(date), 0);
#elif defined(__linux__)
  if (fremovexattr(to, "system.posix_acl_access") != 0 && errno != ENODATA && errno != ENOTSUP) return errno;
  const int code = z_stage1_fs_copy_tags(from, to);
  if (code != 0) return code;
#else
  (void)from;
#endif
  // Without set-user-ID and set-group-ID, which a write takes away too.
  return fchmod(to, old->st_mode & 0777) == 0 ? 0 : errno;
}

// Writes it all and has it reach the disk before anything that follows; returns an errno code.
static int z_stage1_fs_write_through(int to, const char *data, size_t length) {
  while (length > 0) {
    // macOS refuses 2 GB and more at once.
    const ssize_t wrote = write(to, data, length < 0x40000000 ? length : 0x40000000);
    if (wrote < 0 && errno == EINTR) continue;
    if (wrote < 0) return errno;
    data += wrote;
    length -= (size_t)wrote;
  }
#if defined(__APPLE__)
  // fsync leaves the order to the disk here. Not every disk knows this call.
  if (fcntl(to, F_BARRIERFSYNC) == 0) return 0;
#endif
  while (fsync(to) != 0) {
    if (errno != EINTR) return errno;
  }
  return 0;
}

static Z___z_Result_void_String z_stage1_fs_save_native(const Z_String *path, const char *data, size_t length) {
  const char *given = path->data != NULL ? path->data : "";
  // Through links, to the file they name.
  char *target = realpath(given, NULL);
  const bool there = target != NULL;
  int code = there ? 0 : errno;
  int from = -1;
  struct stat old;
  if (there) {
    // Opened to write, which a read-only file refuses, and without waiting for a pipe's reader.
    from = open(target, O_WRONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC);
    if (from < 0 || fstat(from, &old) != 0) code = errno;
    else if (!S_ISREG(old.st_mode)) code = EINVAL;
  } else if (code == ENOENT && lstat(given, &old) != 0) {
    // Nothing there, not even a link to nowhere, whose place a new file would take.
    code = 0;
    target = strdup(given);
    if (target == NULL) abort();
  }
  const char *step = "";
  char *made = NULL;
  int to = -1;
  if (code == 0) {
    const char *slash = strrchr(target, '/');
    const size_t folder = slash != NULL ? (size_t)(slash - target) + 1 : 0;
    made = (__typeof__(made))malloc(folder + 48);
    if (made == NULL) abort();
    memcpy(made, target, folder);
    for (unsigned number = 0; ; number += 1) {
      (void)snprintf(made + folder, 48, ".z-save-%ld-%u", (long)getpid(), number);
      to = open(made, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, there ? 0600 : 0666);
      if (to >= 0 || errno != EEXIST) break;
    }
    if (to < 0) {
      code = errno;
      if (there) step = "could not make a second file beside it: ";
    }
  }
  if (code == 0 && there) {
    code = z_stage1_fs_keep_details(from, to, &old);
    if (code != 0) step = "could not keep its owner, permissions and tags: ";
  }
  if (code == 0) code = z_stage1_fs_write_through(to, data, length);
  if (to >= 0 && close(to) != 0 && code == 0) code = errno;
  if (code == 0 && rename(made, target) != 0) code = errno;
  if (code != 0 && to >= 0) (void)unlink(made);
  if (from >= 0) (void)close(from);
  free(made);
  free(target);
  return code != 0 ? z_stage1_fs_save_failed(step, code) : (Z___z_Result_void_String){ .tag = Z___z_Result_void_StringTag_success };
}
#endif

static Z___z_Result_void_String z_stage1_fs_save(const Z_String *path, const char *data, size_t length) {
  if (path == NULL || (path->length > 0 && memchr(path->data, '\\0', path->length) != NULL)) {
    return (Z___z_Result_void_String){ .tag = Z___z_Result_void_StringTag_failure, .payload = { .failure = z_stage1_string_from_cstring("path contains an embedded null byte") } };
  }
  return z_stage1_fs_save_native(path, data, length);
}

static __attribute__((unused)) Z___z_Result_void_String z_stage1_fs_save_text(const Z_String *path, const Z_String *text) {
  return z_stage1_fs_save(path, text->data, text->length);
}

`;
}

// Apart, for only a program that saves bytes has their type.
export function fsSaveBytesRuntime(): String {
  return `static __attribute__((unused)) Z___z_Result_void_String z_stage1_fs_save_bytes(const Z_String *path, const Z___z_Array_u8 *bytes) {
  return z_stage1_fs_save(path, (const char *)bytes->data, bytes->length);
}

`;
}

// What the C above needs besides the usual headers.
export function fsSaveIncludes(): String {
  return `#if defined(_WIN32)
#include <windows.h>
#else
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#endif
#if defined(__APPLE__)
#include <sys/acl.h>
#include <sys/attr.h>
#include <sys/xattr.h>
#elif defined(__linux__)
#include <sys/xattr.h>
#endif
`;
}
