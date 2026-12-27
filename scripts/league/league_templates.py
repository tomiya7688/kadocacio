from __future__ import annotations

import json
import re
import uuid
from copy import deepcopy
from pathlib import Path

from scripts.core.atomic_file import atomic_write_text
from scripts.league.league_rules import TEMPLATE_NAME_MAX_LENGTH


DEFAULT_TEMPLATE_ID = "default"
DEFAULT_TEMPLATE_NAME = "標準テンプレート"


# {
#   責務: [template_display_name: テンプレートの表示名を決める（ゲームとCLIで共通）]
#   処理: [1: テンプレート名があればその値を文字列にする; 2: 無ければ標準テンプレートは標準の名前、個別はIDを使う]
#   引数: [template_id: テンプレートID; payload: 読んだ元のJSON内容]
#   戻り値: [str: 表示名]
# }
def template_display_name(template_id: str, payload: dict) -> str:
    fallback = DEFAULT_TEMPLATE_NAME if template_id == DEFAULT_TEMPLATE_ID else template_id
    return str(payload.get("テンプレート名", fallback))


def _read_payload(path: Path) -> dict:
    with path.open("r", encoding="utf-8-sig") as file:
        payload = json.load(file)
    if not isinstance(payload, dict):
        raise ValueError("テンプレートJSONの一番外側はオブジェクトにしてください")
    return payload


def _template_path(template_id: str, template_dir: Path) -> Path:
    cleaned = re.sub(r"[^0-9a-zA-Z_-]", "", str(template_id))
    if not cleaned or cleaned == DEFAULT_TEMPLATE_ID:
        raise ValueError("テンプレートIDが不正です")
    path = template_dir / f"{cleaned}.json"
    path.resolve().relative_to(template_dir.resolve())
    return path


def load_template_payload(template_id: str, default_path: Path, template_dir: Path) -> dict:
    template_id = str(template_id or DEFAULT_TEMPLATE_ID)
    path = default_path if template_id == DEFAULT_TEMPLATE_ID else _template_path(template_id, template_dir)
    payload = _read_payload(path)
    return {
        "テンプレートID": template_id,
        "テンプレート名": template_display_name(template_id, payload),
        "リーグ一覧": deepcopy(payload.get("リーグ一覧", [])),
        "トーナメント一覧": deepcopy(payload.get("トーナメント一覧", [])),
    }


def list_league_templates(default_path: Path, template_dir: Path) -> list[dict]:
    try:
        default_payload = load_template_payload(DEFAULT_TEMPLATE_ID, default_path, template_dir)
        default_name = default_payload["テンプレート名"]
    except (OSError, ValueError, TypeError, json.JSONDecodeError):
        default_name = DEFAULT_TEMPLATE_NAME
    entries = [{
        "id": DEFAULT_TEMPLATE_ID,
        "name": default_name,
        "path": default_path,
        "is_default": True,
    }]
    try:
        paths = sorted(template_dir.glob("*.json"), key=lambda path: path.name.casefold())
    except OSError:
        return entries
    for path in paths:
        try:
            payload = _read_payload(path)
            template_id = str(payload.get("テンプレートID", path.stem))
            if template_id == DEFAULT_TEMPLATE_ID or _template_path(template_id, template_dir) != path:
                continue
            name = template_display_name(template_id, payload).strip()
            leagues = payload.get("リーグ一覧", [])
            tournaments = payload.get("トーナメント一覧", [])
            if not name or not isinstance(leagues, list) or not isinstance(tournaments, list):
                continue
        except (OSError, ValueError, TypeError, json.JSONDecodeError):
            continue
        entries.append({"id": template_id, "name": name, "path": path, "is_default": False})
    return entries


# {
#   責務: [save_template_payload: リーグテンプレートの内容を保存先へ原子的に書き出す]
#   処理: [1: 名前を整え空なら例外; 2: 保存先を決めフォルダを作る; 3: 本文をJSON文字列にしてから一意な一時ファイル経由で置き換える]
#   引数: [template_id: テンプレートID（既定はDEFAULT_TEMPLATE_ID）; template_name: 表示名（40字で切る）;
#          definitions: リーグ定義の一覧; tournaments: トーナメント定義の一覧;
#          default_path: 既定テンプレートの保存先; template_dir: 個別テンプレートのフォルダ]
#   戻り値: [None: 保存先を置き換える。失敗は例外かOSError]
#   エラー: [ValueError: 名前が空]
# }
def save_template_payload(
    template_id: str,
    template_name: str,
    definitions: list[dict],
    tournaments: list[dict],
    default_path: Path,
    template_dir: Path,
) -> None:
    template_id = str(template_id or DEFAULT_TEMPLATE_ID)
    name = str(template_name).strip()[:TEMPLATE_NAME_MAX_LENGTH]
    if not name:
        raise ValueError("テンプレート名が空です")
    target = default_path if template_id == DEFAULT_TEMPLATE_ID else _template_path(template_id, template_dir)
    target.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "テンプレート名": name,
        "リーグ一覧": definitions,
        "トーナメント一覧": tournaments,
    }
    if template_id != DEFAULT_TEMPLATE_ID:
        payload = {"テンプレートID": template_id, **payload}
    atomic_write_text(target, json.dumps(payload, ensure_ascii=False, indent=2))


def create_league_template(
    name: str,
    source_payload: dict,
    default_path: Path,
    template_dir: Path,
) -> str:
    clean_name = str(name).strip()[:TEMPLATE_NAME_MAX_LENGTH]
    if not clean_name:
        raise ValueError("テンプレート名が空です")
    if any(entry["name"] == clean_name for entry in list_league_templates(default_path, template_dir)):
        raise ValueError("同じ名前のテンプレートが既にあります")
    template_id = uuid.uuid4().hex
    save_template_payload(
        template_id,
        clean_name,
        deepcopy(source_payload.get("リーグ一覧", [])),
        deepcopy(source_payload.get("トーナメント一覧", [])),
        default_path,
        template_dir,
    )
    return template_id


def rename_league_template(
    template_id: str,
    name: str,
    default_path: Path,
    template_dir: Path,
) -> None:
    clean_name = str(name).strip()[:TEMPLATE_NAME_MAX_LENGTH]
    if not clean_name:
        raise ValueError("テンプレート名が空です")
    if any(
        entry["id"] != template_id and entry["name"] == clean_name
        for entry in list_league_templates(default_path, template_dir)
    ):
        raise ValueError("同じ名前のテンプレートが既にあります")
    payload = load_template_payload(template_id, default_path, template_dir)
    save_template_payload(
        template_id,
        clean_name,
        payload["リーグ一覧"],
        payload["トーナメント一覧"],
        default_path,
        template_dir,
    )


def delete_league_template(template_id: str, template_dir: Path) -> None:
    if str(template_id) == DEFAULT_TEMPLATE_ID:
        raise ValueError("標準テンプレートは削除できません")
    path = _template_path(template_id, template_dir)
    path.unlink()
