#!/usr/bin/env python3
import os
import time
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIST_DIR = os.path.join(ROOT, "dist")
ZIP_NAME = "龙虎灯-本地部署包.zip"
TOP_FOLDER = "龙虎灯-本地部署"
ZIP_PATH = os.path.join(DIST_DIR, ZIP_NAME)

INCLUDE_FILES = [
    "index.html",
    "README.md",
    "使用说明.txt",
    "启动-Mac.command",
    "启动-Windows.bat",
]
INCLUDE_DIRS = [
    "server",
    "assets",
    "media",
    "第三方许可",
]

EXCLUDE_NAMES = {".DS_Store", "__pycache__", "node_modules", ".git", "dist", "scripts", "长明.mp4"}
EXCLUDE_EXTS = {".wav", ".pyc", ".pyo"}
STORED_EXTS = {".mp4", ".m4a", ".png", ".jpg", ".jpeg", ".webp", ".glb"}


def collect_entries():
    entries = []
    for rel in INCLUDE_FILES:
        abs_path = os.path.join(ROOT, rel)
        if not os.path.isfile(abs_path):
            raise FileNotFoundError(f"Missing required file: {abs_path}")
        entries.append((abs_path, f"{TOP_FOLDER}/{rel}"))

    for dir_name in INCLUDE_DIRS:
        dir_path = os.path.join(ROOT, dir_name)
        if not os.path.isdir(dir_path):
            raise FileNotFoundError(f"Missing required directory: {dir_path}")
        for current_root, dirs, files in os.walk(dir_path):
            dirs[:] = sorted(d for d in dirs if d not in EXCLUDE_NAMES)
            for fname in sorted(files):
                if fname in EXCLUDE_NAMES:
                    continue
                _, ext = os.path.splitext(fname)
                if ext.lower() in EXCLUDE_EXTS:
                    continue
                abs_path = os.path.join(current_root, fname)
                rel_path = os.path.relpath(abs_path, ROOT).replace(os.sep, "/")
                entries.append((abs_path, f"{TOP_FOLDER}/{rel_path}"))
    return entries


def build_zip():
    os.makedirs(DIST_DIR, exist_ok=True)
    tmp_path = ZIP_PATH + ".tmp"
    if os.path.exists(tmp_path):
        os.remove(tmp_path)

    entries = collect_entries()
    total_raw_bytes = 0

    with zipfile.ZipFile(tmp_path, "w", allowZip64=True) as zf:
        for abs_path, arcname in entries:
            st = os.stat(abs_path)
            total_raw_bytes += st.st_size
            lt = time.localtime(st.st_mtime)
            dt = (max(1980, lt.tm_year), lt.tm_mon, lt.tm_mday, lt.tm_hour, lt.tm_min, lt.tm_sec)

            info = zipfile.ZipInfo(filename=arcname, date_time=dt)
            info.create_system = 3  # Unix
            info.flag_bits |= 0x800  # UTF-8 filename flag

            is_exec = arcname.endswith("/启动-Mac.command") or arcname.endswith(".py") or arcname.endswith(".rb")
            mode = 0o100755 if is_exec else 0o100644
            info.external_attr = (mode & 0xFFFF) << 16

            _, ext = os.path.splitext(abs_path)
            compress_type = zipfile.ZIP_STORED if ext.lower() in STORED_EXTS else zipfile.ZIP_DEFLATED
            info.compress_type = compress_type

            with open(abs_path, "rb") as src:
                zf.writestr(info, src.read(), compress_type=compress_type)

    with zipfile.ZipFile(tmp_path, "r") as zf:
        bad = zf.testzip()
        if bad is not None:
            raise RuntimeError(f"Zip integrity check failed at: {bad}")

    os.replace(tmp_path, ZIP_PATH)
    zip_size = os.path.getsize(ZIP_PATH)
    print(f"打包完成: {ZIP_PATH}")
    print(f"文件数量: {len(entries)}")
    print(f"原始大小: {total_raw_bytes / (1024 * 1024):.2f} MB")
    print(f"压缩包大小: {zip_size / (1024 * 1024):.2f} MB")


if __name__ == "__main__":
    build_zip()
