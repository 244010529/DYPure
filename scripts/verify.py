#!/usr/bin/env python3
"""DYPure 五重静态校验门禁（本地与 GitHub Actions 共用）。"""

import re
import sys
from pathlib import Path
from collections import defaultdict

repo_root = Path(__file__).resolve().parent.parent
root = repo_root / "src"
hdr = (root / "Headers/DouyinHeaders.h").read_text(encoding="utf-8")

new_dirs = {
    "PlaybackEnhance", "InteractionEnhance", "MediaExtra", "LivePurify",
    "AntiDetect", "ChatEnhance", "RewardAdSkip",
    "LiveExtra", "PrivacyExtra", "LocalSpoof", "ChatPro", "PrivacyLock"
}
hooks = defaultdict(lambda: defaultdict(list))
jb_hits = []
fwd_hits = []
dup_iface = []

for p in sorted(root.rglob("*")):
    if not p.is_file() or p.suffix.lower() not in (".x", ".xm", ".m", ".mm", ".h", ".c"):
        continue
    rel = str(p.relative_to(root)).replace("\\", "/")
    text = p.read_text(encoding="utf-8", errors="replace")

    for pat in [r"/var/jb/", r"/var/mobile/Library/", r"\bjbroot\s*\("]:
        if re.search(pat, text):
            jb_hits.append((rel, pat))

    is_new = any(nd in rel.split("/") for nd in new_dirs)
    if is_new and p.suffix == ".xm":
        for m in re.finditer(r"(?m)^@interface\s+([A-Za-z0-9_]+)\s*:", text):
            cls = m.group(1)
            if re.search(rf"(?m)^@interface\s+{cls}\s*:", hdr):
                dup_iface.append((rel, cls))
        for b in re.split(r"(?m)^%hook\s+", text)[1:]:
            cls = b.splitlines()[0].strip()
            body = b.split("%end")[0]
            if (
                re.search(r"\[self\s+", body)
                and not re.search(rf"@interface\s+{cls}\b", hdr)
                and not re.search(rf"@interface\s+{cls}\b", text)
                and cls not in ("UIViewController", "UITextField", "UITextView", "UIView", "UIWindow")
            ):
                fwd_hits.append((rel, cls))

    cur_cls = None
    for line in text.splitlines():
        m = re.match(r"^\s*%hook\s+([A-Za-z0-9_]+)", line)
        if m:
            cur_cls = m.group(1)
            continue
        if re.match(r"^\s*%end\b", line):
            cur_cls = None
            continue
        if cur_cls:
            mm = re.match(r"^\s*([+-])\s*\([^)]+\)\s*([A-Za-z0-9_:]+)", line)
            if mm:
                sign = mm.group(1)
                rest = re.sub(r"^\s*[+-]\s*\([^)]+\)\s*", "", line.strip()).split("{")[0].strip()
                if ":" in rest:
                    sel = sign + "".join(x + ":" for x in re.findall(r"([A-Za-z0-9_]+)\s*:", rest))
                else:
                    tok = re.match(r"([A-Za-z0-9_]+)", rest)
                    sel = sign + (tok.group(1) if tok else rest)
                hooks[cur_cls][sel].append(rel)

failed = False

print("=== 1. HOOK CONFLICTS INVOLVING NEW MODULES ===")
c_cnt = 0
for cls, methods in sorted(hooks.items()):
    for sel, files in sorted(methods.items()):
        if len(files) > 1 and any(any(nd in f.split("/") for nd in new_dirs) for f in files):
            c_cnt += 1
            print(f"  CONFLICT: {cls} {sel} -> {files}")
if c_cnt == 0:
    print("  PASS: 0 conflicts!")
else:
    failed = True

print("=== 2. JAILBREAK PATHS ===")
if not jb_hits:
    print("  PASS: 0 hits!")
else:
    print("  FAIL:", jb_hits)
    failed = True

print("=== 3. DUPLICATE @interface WITH DouyinHeaders.h ===")
if not dup_iface:
    print("  PASS: 0 duplicates!")
else:
    print("  FAIL:", dup_iface)
    failed = True

print("=== 4. FORWARD DECL [self ...] IN NEW MODULES ===")
if not fwd_hits:
    print("  PASS: 0 forward decl issues!")
else:
    print("  FAIL:", fwd_hits)
    failed = True

keys_txt = (root / "Shared/DKKeys.h").read_text(encoding="utf-8")
layout_txt = (root / "Settings/DKSettingsLayout.m").read_text(encoding="utf-8")
all_src = "\n".join(p.read_text(encoding="utf-8", errors="replace") for p in root.rglob("*.xm"))
start_idx = keys_txt.find("播放与画质增强")
new_keys = re.findall(r"static NSString \*const (DKKey[A-Za-z0-9_]+)\s*=", keys_txt[start_idx:])
missing_reg = [k for k in new_keys if f"DKSettingsRegister({k}," not in all_src]
missing_lay = [k for k in new_keys if k not in layout_txt]
print(f"=== 5. KEYS CHECK ({len(new_keys)} total new keys) ===")
print("  Missing Register:", missing_reg)
print("  Missing Layout  :", missing_lay)
if not missing_reg and not missing_lay:
    print("  PASS!")
else:
    print("  FAIL!")
    failed = True

sys.exit(1 if failed else 0)
