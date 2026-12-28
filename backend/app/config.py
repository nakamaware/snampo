"""設定管理モジュール

環境変数の読み込み、定数の定義、APIキーの管理を行います。
"""

import os

from dotenv import load_dotenv

# .envファイルから環境変数を読み込む
load_dotenv()

# リクエストタイムアウト定数 (秒)
REQUEST_TIMEOUT_SECONDS = 15

# ルート生成のリトライ回数
ROUTE_GENERATION_MAX_RETRY_COUNT = 3

# キャッシュTTL定数 (秒) - 24時間
CACHE_TTL_SECONDS = 86400

# ランドマーク検索の設定
LANDMARK_SEARCH_TARGET_COUNT = 5  # 目標件数
LANDMARK_SEARCH_MAX_CALLS = 8  # 最大API呼び出し回数
LANDMARK_DISTANCE_TOLERANCE_PERCENT = 15.0  # 許容誤差 (%)
LANDMARK_SEARCH_TIME_BUDGET_MS = 3000  # タイムアウト予算 (ミリ秒)
MIN_SEARCH_RADIUS_M = 50  # Google Maps Nearby Search APIの最小検索半径 (メートル)
PLACES_API_MAX_SEARCH_RADIUS_M = 50000  # Places API searchNearby の最大検索半径 (メートル)
MIDPOINT_MIN_SEARCH_RADIUS_M = 300  # 中間地点検索の最小半径 (メートル)
MIDPOINT_DEDUP_MIN_DISTANCE_TO_DESTINATION_M = 10  # 中間地点と最終目的地の重複判定 (メートル)
SAME_FACILITY_MAX_DISTANCE_M = 300  # 同じ名前の施設を、同じものとみなす距離 (メートル)

# Directions API制約
DIRECTIONS_API_MAX_WAYPOINTS = 25  # origin/destination を除く waypoint 最大数

# ランドマーク検索対象のタイプ
# 参考: https://developers.google.com/maps/documentation/places/web-service/place-types?hl=ja
LANDMARK_INCLUDED_TYPES = [
    # 🏞️ 自然・屋外
    "beach",
    "national_park",
    "state_park",
    "park",
    "city_park",
    "garden",
    "botanical_garden",
    "hiking_area",
    "picnic_ground",
    "plaza",
    "marina",
    # 🏛️ 文化・ランドマーク
    "castle",
    "art_museum",
    "museum",
    "history_museum",
    "historical_landmark",
    "performing_arts_theater",
    "concert_hall",
    "opera_house",
    "philharmonic_hall",
    "planetarium",
    # 🎡 エンタメ・映え
    "amusement_park",
    "aquarium",
    "ferris_wheel",
    "observation_deck",
    "amphitheatre",
    "cycling_park",
    "skateboard_park",
    "dog_park",
    # ☕ 軽い立ち寄り
    "cafe",
    "coffee_shop",
    "coffee_stand",
    "bakery",
    "ice_cream_shop",
    "dessert_shop",
    "tea_house",
    # 🛍️ 発見系
    "book_store",
    "gift_shop",
    "market",
    "farmers_market",
    "flea_market",
    "shopping_mall",
    # 🧘‍♂️ チル
    "spa",
    "sauna",
    "public_bath",
    # 🏕️ 非日常・雰囲気
    "campground",
    "cottage",
    "japanese_inn",
    "resort_hotel",
]

# 目的地のランドマーク検索をApple Maps Server APIで行うときの検索語。先頭から順に使う
APPLE_LANDMARK_SEARCH_QUERIES = (
    "公園",
    "神社",
    "寺",
    "カフェ",
    "博物館",
    "城",
    "展望台",
    "パン",
    "温泉",
    "滝",
    "美術館",
    "銭湯",
    "道の駅",
    "灯台",
    "湖",
    "キャンプ",
    "遊園地",
)
# 上の検索語で足りないときに、円周上の点で順に使う検索語
APPLE_LANDMARK_CIRCLE_QUERIES = ("公園", "神社", "カフェ", "博物館", "城", "展望台")
# 目的地の検索を続ける時間 (秒)。過ぎたら次の検索をせず、見つかった分で進む。
# アプリは30秒で待つのをやめるため、後に続く画像とルートの取得の時間を残す
APPLE_LANDMARK_SEARCH_TIME_LIMIT_SECONDS = 10
# Apple Mapsへの1回の要求を待つ時間 (秒)。上の制限は要求の合間にしか確かめられず、
# 共通の15秒を使うと、制限の直前に始めた要求で合計が25秒近くになるため、短くする
APPLE_MAPS_REQUEST_TIMEOUT_SECONDS = 5

# 環境変数からGoogle APIキーを取得
GOOGLE_API_KEY = os.environ.get("GOOGLE_API_KEY")
if not GOOGLE_API_KEY:
    raise ValueError(
        "GOOGLE_API_KEY環境変数が設定されていません。.envファイルまたは環境変数に設定してください。"
    )

# 環境 (dev または prod) を取得
ENV = os.environ.get("ENV", "dev")

# 目的地のランドマーク検索に使うサービス (google または apple)
LANDMARK_SEARCH_PROVIDER = os.environ.get("LANDMARK_SEARCH_PROVIDER") or "google"
if LANDMARK_SEARCH_PROVIDER not in ("google", "apple"):
    raise ValueError("LANDMARK_SEARCH_PROVIDERにはgoogleまたはappleを設定してください。")

# Apple Maps Server APIの認証情報 (LANDMARK_SEARCH_PROVIDER=appleのときだけ必須)
APPLE_TEAM_ID = os.environ.get("APPLE_TEAM_ID", "")
APPLE_MAPS_KEY_ID = os.environ.get("APPLE_MAPS_KEY_ID", "")
APPLE_MAPS_PRIVATE_KEY = os.environ.get("APPLE_MAPS_PRIVATE_KEY", "")
if LANDMARK_SEARCH_PROVIDER == "apple":
    _missing = [
        name
        for name, value in (
            ("APPLE_TEAM_ID", APPLE_TEAM_ID),
            ("APPLE_MAPS_KEY_ID", APPLE_MAPS_KEY_ID),
            ("APPLE_MAPS_PRIVATE_KEY", APPLE_MAPS_PRIVATE_KEY),
        )
        if not value
    ]
    if _missing:
        raise ValueError(
            f"LANDMARK_SEARCH_PROVIDER=appleに必要な環境変数がありません: {', '.join(_missing)}"
        )
