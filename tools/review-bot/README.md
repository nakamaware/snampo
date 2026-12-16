# スナんぽ レビューボット

PR を読んで指摘を返す、自分たちのレビューボットです。いまは **コメントだけを返す最初の版** で、
承認や変更の依頼は出しません。判定の結果は、レビュー本文の 1 行目に「本番ならこうする」と書きます。

設計: https://claude.ai/artifact/ULJ4mSUkbh1B7zYS1ESkMe

## 動き

1. GitHub App の通知 (`pull_request` の opened / synchronize / reopened / ready_for_review) を受ける
2. 署名を確かめ、同じ通知の 2 回目は捨て、仕事を列に積んで 1 秒ほどで返事をする
3. 処理係が PR を API で読み直し、コードで分かることを先に確かめる
   (書いた人の権限、危ないパス、Dependabot のメジャー更新、差分の大きさ、鍵らしい文字列)
4. Gemini に 1 回だけ聞いて、指摘を JSON で受け取る
5. 判定のはしご (9 段) で出口を決め、コメントのレビューを出す。読んでいるあいだに push があれば出さない
6. 1 時間おきに、届かなかった通知を GitHub に届け直してもらう

決まり (危ないパスなど) は既定ブランチの `.github/review-bot/config.yml` から、
AI への指示は `.github/review-bot/prompt.md` から読みます。PR の中のファイルは読みません。

## 置き場所を選ばない作り

本体は「差し込み口」(`ports.py`) だけを使い、置き場所ごとの部品を差し替えます。

| 差し込み口 | 自分のサーバー / Docker | Cloud Run |
|---|---|---|
| 列 | SQLite に残す、プロセスの中の処理係 | Cloud Tasks |
| 記録 | SQLite | Firestore |
| 鍵 | 環境変数か `*_FILE` | Secret Manager を環境変数で渡す |
| 時計 | プロセスの中の時計 | Cloud Scheduler |

```sh
review-bot serve --role all      # 自分のサーバーで全部 (REVIEW_BOT_BACKEND=local)
review-bot serve --role hook     # 受け口だけ (Cloud Run の公開側)
review-bot serve --role worker   # 処理係だけ (Cloud Run の非公開側)
review-bot run --event event.json --event-name pull_request   # 1 回だけ
review-bot redeliver             # 届かなかった通知を届け直す
```

例: `deploy/docker-compose.yml` (自分のサーバー)、`deploy/cloudrun/README.md` (Cloud Run)。

## 手元で動かす

```sh
cd tools/review-bot
uv sync
uv run pytest
uv run ruff check . && uv run ruff format --check .
```

テストは GitHub と Gemini を偽物に差し替えるので、鍵もネットもいりません。

## 動かす前に管理者がすること

- GitHub App を作る (権限: Pull requests 読み書き、Contents 読み、Metadata 読み、Issues 読み書き。
  通知: Pull request)
- App の秘密鍵と Webhook の合言葉を作り、置き場所の鍵の入れ物にしまう
- App を nakamaware/snampo に入れ、Webhook の URL を受け口に向ける
- Gemini の API キーを用意する

## 環境変数

| 名前 | 意味 |
|---|---|
| `GITHUB_APP_ID` | App の番号 |
| `GITHUB_APP_PRIVATE_KEY` (`_FILE`) | App の秘密鍵 |
| `GITHUB_WEBHOOK_SECRET` (`_FILE`) | Webhook の合言葉 |
| `GEMINI_API_KEY` (`_FILE`) | Gemini の API キー |
| `REVIEW_BOT_GEMINI_MODELS` | 試す順のモデル名 (カンマ区切り) |
| `REVIEW_BOT_BACKEND` | `local` か `gcp` |
| `REVIEW_BOT_ROLE` | `all` / `hook` / `worker` |
| `REVIEW_BOT_WORKER_TOKEN` | 処理係の口を合言葉で守るとき |
| `REVIEW_BOT_DATA_DIR` | SQLite を置く場所 |

## まだ作っていないもの

- 承認・変更の依頼 (コメントだけの版で様子を見てから)
- 返信を読んで学ぶこと、スレッドでの会話、直ったら閉じること
- 自動のデプロイ
