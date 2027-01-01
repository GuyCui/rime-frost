#!/usr/bin/env python3
"""Build the maintained 26-key Flypy package from a full rime-frost checkout.

The repository may contain many schemas and data files.  This builder starts
from an explicit runtime closure and never copies the repository tree wholesale.
It reapplies the local Flypy/Hamster patches after every upstream update, so a
removed T9/14-key/full-pinyin file cannot return just because it exists upstream.

Examples:

    python3 scripts/build_flypy_package.py \
      --output dist/白霜小鹤双拼方案包.zip

    # Preserve the user's custom_phrase.txt from the previously installed ZIP.
    python3 scripts/build_flypy_package.py \
      --preserve-from "/path/to/白霜小鹤双拼方案包.zip" \
      --output dist/白霜小鹤双拼方案包.zip
"""

from __future__ import annotations

import argparse
import re
import shutil
import tempfile
import zipfile
from pathlib import Path

import yaml


TARGET_SCHEMA = "rime_frost_double_pinyin_flypy.schema.yaml"
DEPENDENCY_SCHEMAS = [
    "melt_eng.schema.yaml",
    "radical_pinyin.schema.yaml",
    "rime_frost_aux.schema.yaml",
]
ROOT_RUNTIME = [
    "default.yaml",
    TARGET_SCHEMA,
    *DEPENDENCY_SCHEMAS,
    "rime_frost.dict.yaml",
    "melt_eng.dict.yaml",
    "radical_pinyin.dict.yaml",
    "rime_frost_aux.dict.yaml",
    "melt_eng_algebra.yaml",
    "melt_eng_algebra_common.yaml",
    "radical_pinyin_algebra.yaml",
    "symbols_v.yaml",
    "zh-moqi.gram",
    "predict.db",
    "LICENSE",
]
LUA_AUX_DATA = "lua/aux_code/moqi_aux_code.txt"
EXCLUDED_OPTIONAL_TABLES = {"cn_dicts/GB18030-2022"}


def fail(message: str) -> None:
    raise SystemExit(f"错误: {message}")


def read_text(root: Path, rel: str) -> str:
    path = root / rel
    if not path.is_file():
        fail(f"缺少运行时文件: {rel}")
    return path.read_text(encoding="utf-8")


def copy_file(source: Path, stage: Path, rel: str) -> None:
    src = source / rel
    if not src.is_file():
        fail(f"缺少运行时文件: {rel}")
    dst = stage / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)


def copy_bytes(data: bytes, stage: Path, rel: str) -> None:
    dst = stage / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_bytes(data)


def dict_header(path: Path) -> dict:
    text = path.read_text(encoding="utf-8")
    header = text.split("...", 1)[0] + "...\n"
    try:
        result = yaml.safe_load(header) or {}
    except yaml.YAMLError as exc:
        fail(f"词库头部无法解析 {path}: {exc}")
    if not isinstance(result, dict):
        fail(f"词库头部不是映射: {path}")
    return result


def copy_import_tables(
    source: Path,
    stage: Path,
    dict_rel: str,
    seen: set[str] | None = None,
    text_override: str | None = None,
    excluded_tables: set[str] | None = None,
) -> None:
    """Copy a dictionary and recursively close its import_tables graph."""
    if seen is None:
        seen = set()
    if dict_rel in seen:
        return
    seen.add(dict_rel)
    if text_override is None:
        copy_file(source, stage, dict_rel)
    else:
        write_text(stage, dict_rel, text_override)
    for table in dict_header(stage / dict_rel).get("import_tables") or []:
        if excluded_tables and table in excluded_tables:
            continue
        copy_import_tables(source, stage, f"{table}.dict.yaml", seen)


def patch_main_dictionary(text: str) -> str:
    """Exclude the optional GB18030-2022 extension table for Hamster mobile."""
    text = re.sub(
        r"(?m)^[ \t]*-[ \t]*cn_dicts/GB18030-2022(?:[ \t]+#.*)?\r?\n",
        "",
        text,
    )
    try:
        meta = yaml.safe_load(text.split("...", 1)[0] + "...\n") or {}
    except yaml.YAMLError as exc:
        fail(f"过滤 GB18030 import 后 rime_frost.dict.yaml 头部无法解析: {exc}")
    if "cn_dicts/GB18030-2022" in (meta.get("import_tables") or []):
        fail("rime_frost.dict.yaml 仍导入 GB18030-2022，拒绝生成包")
    return text


def trim_named_yaml(source: Path, name: str) -> str:
    """Keep one named top-level algebra and its common include only."""
    text = read_text(source, name)
    match = re.search(r"(?ms)^algebra_flypy:\n.*?(?=^algebra_[a-z_]+:|\Z)", text)
    if not match:
        fail(f"{name} 中找不到 algebra_flypy")
    return "# 本精简包只保留小鹤双拼规则。\n" + match.group(0).rstrip() + "\n"


def write_text(stage: Path, rel: str, text: str) -> None:
    dst = stage / rel
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(text, encoding="utf-8")


def patch_default(text: str) -> str:
    replacement = (
        "schema_list:\n"
        "  # 精简包默认只启用 26 键白霜小鹤双拼。\n"
        "  - schema: rime_frost_double_pinyin_flypy\n"
    )
    pattern = r"(?ms)^schema_list:\n.*?(?=^\s*\n# 菜单)"
    patched, count = re.subn(pattern, replacement, text, count=1)
    if count != 1:
        fail("default.yaml 找不到 schema_list 区块")
    if "    - aux_hint\n" not in patched:
        anchor = "    - pin_cand\n"
        if anchor not in patched:
            fail("default.yaml 找不到 save_options/pin_cand 位置")
        patched = patched.replace(anchor, anchor + "    - aux_hint\n", 1)
    return patched


def patch_dependency_schema(text: str, dependency: str) -> str:
    """Make the active dependency algebra Flypy and drop stale exports."""
    if dependency == "melt_eng.schema.yaml":
        active = "melt_eng_algebra:/algebra_flypy"
        comment = "# 精简包只提供小鹤双拼英文派生规则。\n"
    else:
        active = "radical_pinyin_algebra:/algebra_flypy"
        comment = "# 精简包只提供小鹤双拼部件反查规则。\n"
    # Upstream may change the old default include. Locate the active
    # speller/algebra block structurally and replace its first include; fail
    # loudly if the schema shape changes instead of silently using wrong codes.
    speller = text.find("speller:\n")
    algebra = text.find("  algebra:\n", speller)
    if speller < 0 or algebra < 0:
        fail(f"{dependency} 找不到 speller/algebra 区块")
    include = text.find("    __include:", algebra)
    next_section = text.find("\n\n", include)
    if include < 0 or (next_section >= 0 and include > next_section):
        fail(f"{dependency} 的 speller/algebra 找不到 __include")
    line_end = text.find("\n", include)
    text = text[:include] + f"    __include: {active}" + text[line_end:]
    # The compatibility algebra exports are not needed by this package and
    # would refer to removed variants after the algebra file is trimmed.
    markers = [
        pos for pos in (
            text.find("\n# 兼容已有的外部引用"),
            text.find("\n# 仅提供当前精简配置需要"),
            text.find("\nalgebra_common:"),
            text.find("\nalgebra_pinyin:"),
        )
        if pos >= 0
    ]
    if markers:
        marker_pos = min(markers)
        text = text[:marker_pos] + "\n" + comment + (
            "algebra_flypy:\n"
            f"  __include: {active}\n"
        )
    return text


def patch_target_schema(text: str) -> str:
    # Replace the complete translator preedit_format list.  This is the only
    # display projection; speller/algebra remains sourced from upstream.
    start = text.find("  preedit_format:")
    end = text.find("\n\n# 次翻译器", start + 1)
    if start < 0 or end < 0:
        fail(f"{TARGET_SCHEMA} 找不到 translator.preedit_format")
    text = (
        text[:start]
        + "  # 保留连续原始小鹤码，移除 Rime 自动音节空格。\n"
        + '  preedit_format:\n    - "xform/[ ]+//"\n'
        + text[end:]
    )

    if "- lua_processor@*hint_cycle" not in text:
        text = text.replace(
            "  processors:\n",
            "  processors:\n    - lua_processor@*hint_cycle\n",
            1,
        )
    if "name: double_pinyin_hint" not in text:
        text = text.replace(
            "  - name: traditionalization\n",
            (
                "  - name: double_pinyin_hint\n"
                "    reset: 0\n"
                "    states: [ 韵母提示关, 韵母提示开 ]\n"
                "  - name: traditionalization\n"
            ),
            1,
        )
    if "name: aux_hint" not in text:
        text = text.replace(
            "  - name: traditionalization\n",
            (
                "  - name: aux_hint\n"
                "    reset: 0\n"
                "    states: [ 辅码提示关, 辅码提示开 ]\n"
                "  - name: traditionalization\n"
            ),
            1,
        )
    if "lua_filter@*aux_lookup_filter*comment_filter" not in text:
        anchor = "    - simplifier@mars"
        if anchor not in text:
            fail(f"{TARGET_SCHEMA} 找不到 mars filter 位置")
        text = text.replace(
            anchor,
            anchor + "\n    - lua_filter@*aux_lookup_filter*comment_filter",
            1,
        )
    if "    - predictor\n" not in text:
        if "    - key_binder\n" not in text:
            fail(f"{TARGET_SCHEMA} 找不到 key_binder processor 位置")
        text = text.replace(
            "    - key_binder\n",
            "    - predictor\n    - key_binder\n",
            1,
        )
    if "    - predict_translator\n" not in text:
        if "    - punct_translator\n" not in text:
            fail(f"{TARGET_SCHEMA} 找不到 punct_translator 位置")
        text = text.replace(
            "    - punct_translator\n",
            "    - predict_translator\n    - punct_translator\n",
            1,
        )
    if "name: prediction" not in text:
        if "# 输入引擎\n" not in text:
            fail(f"{TARGET_SCHEMA} 找不到输入引擎位置")
        text = text.replace(
            "# 输入引擎\n",
            "  - name: prediction\n"
            "    reset: 1\n"
            "    states: [ 联想关, 联想开 ]\n\n"
            "# 输入引擎\n",
            1,
        )
    text = re.sub(
        r'(?m)^\s*calculator:\s*"\^\[Vv\]\.\*\$".*$',
        '    calculator: "^V.*$"                 # 仅大写 V 进入计算器',
        text,
        count=1,
    )
    # 白霜日期命令统一使用斜杠入口；/sj 输出 YYYY-MM-DD HH:MM:SS。
    # 旧版裸关键词配置只用于兜底修复，最终必须为 /rq /sj /jq /xq /ts /nl。
    text = re.sub(
        r"(?m)^date_translator:\n.*?(?=\n\n)",
        "date_translator:\n"
        "  date: /rq             # 日期：2022-11-29\n"
        "  week: /xq             # 星期：星期二\n"
        "  datetime: /sj         # 日期时间：2022-11-29 18:13:11\n"
        "  timestamp: /ts        # 时间戳：1669716794\n"
        "  jq: /jq               # 24 节气；今天的节气、未来节气优先，已过节气排后",
        text,
        count=1,
    )
    text = re.sub(r"(?m)^lunar:\s*.*$", "lunar: /nl      # 农历： 二〇二三年冬月二十 癸卯年（兔）冬月二十", text, count=1)
    for needle in ("date: /rq", "datetime: /sj", "lunar: /nl"):
        if needle not in text:
            fail(f"{TARGET_SCHEMA} 缺少斜杠命令配置: {needle}")
    date_pattern = '    date_time: "^/(rq|sj|jq|xq|ts|nl)$"'
    if date_pattern not in text:
        anchor = '    calculator: "^V.*$"'
        if anchor not in text:
            fail(f"{TARGET_SCHEMA} 找不到 calculator recognizer 位置")
        end = text.find("\n", text.find(anchor))
        text = (
            text[:end]
            + "\n"
            + date_pattern
            + "  # 裸关键词必须作为完整段交给 date_translator"
            + text[end:]
        )
    if "calculator:\n  trigger: V" not in text:
        text = text.replace(
            "# 从 default 继承快捷键",
            "# 皮肤计算器入口使用大写 V。\ncalculator:\n  trigger: V\n\n"
            "# 从 default 继承快捷键",
            1,
        )
    if "hint_cycle:\n  option: double_pinyin_hint" not in text:
        text = text.replace(
            "# 从 default 继承快捷键",
            "# 皮肤动态提示联动。\n"
            "hint_cycle:\n"
            "  option: double_pinyin_hint\n"
            "  legacy_option: flypy_hint\n\n"
            "# 从 default 继承快捷键",
            1,
        )
    if "predictor:\n  db: predict.db" not in text:
        if "# 从 default 继承快捷键" not in text:
            fail(f"{TARGET_SCHEMA} 找不到 predictor 配置插入位置")
        text = text.replace(
            "# 从 default 继承快捷键",
            "predictor:\n"
            "  db: predict.db\n"
            "  max_candidates: 4\n"
            "  max_iterations: 1\n\n"
            "# 从 default 继承快捷键",
            1,
        )
    return text


def opencc_closure(source: Path, stage: Path, schema_text: str) -> None:
    configs = set(re.findall(r"opencc_config:\s*([^\s#]+)", schema_text))
    for name in sorted(configs):
        name = name.removesuffix(".json")
        rel = f"opencc/{name}.json"
        copy_file(source, stage, rel)
        raw = (source / rel).read_text(encoding="utf-8")
        for file_name in re.findall(r'"file"\s*:\s*"([^"]+)"', raw):
            copy_file(source, stage, f"opencc/{file_name}")
    for file_name in ("chinese_english.txt", "english_chinese.txt"):
        copy_file(source, stage, f"opencc/{file_name}")


def lua_closure(source: Path, stage: Path, schema_text: str) -> None:
    names = set(re.findall(r"lua_(?:processor|translator|filter)@\*([A-Za-z0-9_]+)", schema_text))
    for name in sorted(names):
        copy_file(source, stage, f"lua/{name}.lua")
    copy_file(source, stage, LUA_AUX_DATA)
    # Keep directly required sibling modules if a future upstream module adds
    # one. Do not copy the whole lua directory.
    for path in list((stage / "lua").glob("*.lua")):
        for dep in re.findall(r'require\(["\']([A-Za-z0-9_./-]+)["\']\)', path.read_text(encoding="utf-8")):
            if "/" in dep or dep in {"rime_api"}:
                continue
            candidate = f"lua/{dep}.lua"
            if (source / candidate).is_file():
                copy_file(source, stage, candidate)


def preserved_bytes(preserve: Path | None, rel: str) -> bytes | None:
    if preserve is None:
        return None
    if preserve.is_dir():
        path = preserve / rel
        return path.read_bytes() if path.is_file() else None
    if preserve.is_file() and preserve.suffix.lower() == ".zip":
        with zipfile.ZipFile(preserve) as archive:
            candidates = [rel]
            candidates.extend(
                name for name in archive.namelist()
                if name.endswith("/" + rel)
            )
            for candidate in candidates:
                try:
                    return archive.read(candidate)
                except KeyError:
                    continue
            return None
    fail(f"--preserve-from 不是目录或 ZIP: {preserve}")


def build(source: Path, output: Path, preserve: Path | None) -> None:
    with tempfile.TemporaryDirectory(prefix="rime-flypy-package-") as temp:
        stage = Path(temp) / "package"
        stage.mkdir()
        for rel in ROOT_RUNTIME:
            copy_file(source, stage, rel)

        # Dynamic dictionary closure: new imported cells flow in; commented
        # or unrelated dictionaries never do.
        dict_seen: set[str] = set()
        main_dictionary = patch_main_dictionary(read_text(source, "rime_frost.dict.yaml"))
        copy_import_tables(
            source,
            stage,
            "rime_frost.dict.yaml",
            dict_seen,
            text_override=main_dictionary,
            excluded_tables=EXCLUDED_OPTIONAL_TABLES,
        )
        copy_import_tables(source, stage, "melt_eng.dict.yaml", dict_seen)
        copy_file(source, stage, "en_dicts/cn_en_flypy.txt")

        # Local runtime patch is versioned in the checkout, so it survives
        # upstream pulls and is included on every rebuild.
        copy_file(source, stage, "lua/hint_cycle.lua")

        # Apply deterministic local patches after copying upstream files.
        write_text(stage, "default.yaml", patch_default(read_text(source, "default.yaml")))
        target_schema = patch_target_schema(read_text(source, TARGET_SCHEMA))
        write_text(stage, TARGET_SCHEMA, target_schema)
        for rel in DEPENDENCY_SCHEMAS[:2]:
            write_text(stage, rel, patch_dependency_schema(read_text(source, rel), rel))
        write_text(stage, "melt_eng_algebra.yaml", trim_named_yaml(source, "melt_eng_algebra.yaml"))
        write_text(stage, "radical_pinyin_algebra.yaml", trim_named_yaml(source, "radical_pinyin_algebra.yaml"))

        # OpenCC and Lua are derived from the patched target schema, not from
        # the full repository tree.
        opencc_closure(source, stage, target_schema)
        lua_closure(source, stage, target_schema)

        # Keep user-authored phrase data only when explicitly requested.
        preserved_phrase = preserved_bytes(preserve, "custom_phrase.txt")
        if preserved_phrase is not None:
            copy_bytes(preserved_phrase, stage, "custom_phrase.txt")
        elif (source / "custom_phrase.txt").is_file():
            copy_file(source, stage, "custom_phrase.txt")

        # Package-facing docs are useful, but no source scripts, images, tests,
        # other schemas, or deleted variant data are copied.
        for rel in ("README.md", "Hamster3-Frost-适配说明.md"):
            if (source / rel).is_file():
                copy_file(source, stage, rel)

        output.parent.mkdir(parents=True, exist_ok=True)
        output.unlink(missing_ok=True)
        files = sorted(p for p in stage.rglob("*") if p.is_file())
        # Dictionary text dominates the package. Level 1 keeps rebuilds fast
        # on mobile-oriented workstations while retaining a compressed ZIP.
        with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED, compresslevel=1) as archive:
            for path in files:
                archive.write(path, path.relative_to(stage).as_posix())
        with zipfile.ZipFile(output) as archive:
            if archive.testzip() is not None:
                fail("生成的 ZIP 完整性检查失败")
            names = set(archive.namelist())
            required = {
                TARGET_SCHEMA,
                "default.yaml",
                "melt_eng.schema.yaml",
                "melt_eng.dict.yaml",
                "radical_pinyin.schema.yaml",
                "radical_pinyin.dict.yaml",
                "rime_frost_aux.schema.yaml",
                "rime_frost_aux.dict.yaml",
                "rime_frost.dict.yaml",
                "lua/hint_cycle.lua",
                "lua/calculator.lua",
                "lua/aux_code/moqi_aux_code.txt",
                "custom_phrase.txt",
                "zh-moqi.gram",
                "predict.db",
            }
            missing = sorted(required - names)
            if missing:
                fail(f"生成包缺少白名单文件: {missing}")
            forbidden_tokens = (
                "14key", "_mspy", "_sogou", "_abc", "_ziguang", "_t9",
                "rime_frost.schema.yaml", "rime_frost_wubi86", "bopomofo",
                "cangjie", "stroke", "luna_pinyin", "GB18030-2022.dict.yaml",
            )
            forbidden = sorted(
                name for name in names
                if any(token in name for token in forbidden_tokens)
            )
            if forbidden:
                fail(f"精简包出现被剔除的文件: {forbidden}")
            target = archive.read(TARGET_SCHEMA).decode("utf-8")
            if 'preedit_format:\n    - "xform/[ ]+//' not in target:
                fail("精简包没有应用 raw Flypy 预编辑补丁")
            if 'calculator: "^V.*$"' not in target:
                fail("精简包 calculator recognizer 不是大写 V 边界")
            if 'date_time: "^/(rq|sj|jq|xq|ts|nl)$"' not in target:
                fail("精简包缺少斜杠日期时间 recognizer")
            for needle in ("date: /rq", "datetime: /sj", "jq: /jq", "lunar: /nl"):
                if needle not in target:
                    fail(f"精简包缺少斜杠命令配置: {needle}")
            if "    - predictor\n" not in target or "    - predict_translator\n" not in target:
                fail("精简包没有接入 librime-predict 组件")
            if "name: prediction" not in target or "predictor:\n  db: predict.db" not in target:
                fail("精简包缺少 prediction 开关或 predict.db 配置")
            for dependency in ("melt_eng.schema.yaml", "radical_pinyin.schema.yaml"):
                dependency_text = archive.read(dependency).decode("utf-8")
                if dependency_text.count("algebra_flypy:") != 1:
                    fail(f"{dependency} 的 algebra_flypy 导出数量异常")
        print(f"已生成 {output}：{len(files)} 个文件，{output.stat().st_size} bytes")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=Path(__file__).resolve().parent.parent)
    parser.add_argument("--output", type=Path, default=Path("dist/白霜小鹤双拼方案包.zip"))
    parser.add_argument("--preserve-from", type=Path, help="旧 ZIP 或已解压包目录；只读取 custom_phrase.txt/模型等显式保留文件")
    args = parser.parse_args()
    build(args.source.resolve(), args.output.resolve(), args.preserve_from.resolve() if args.preserve_from else None)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
