# Cloud Run に置くとき

同じ箱 (`tools/review-bot/Dockerfile`) を、役割を変えて 2 つのサービスとして置きます。
ここに書いたコマンドは、管理者が自分の手で 1 回だけ流すためのものです。
まだ自動のデプロイはありません。

| サービス | 役割 | 外から呼べるか |
|---|---|---|
| review-hook | 通知を確かめて Cloud Tasks に積む | 呼べる (`--allow-unauthenticated`) |
| review-worker | 積まれた仕事でレビューする | 呼べない (Cloud Tasks のサービスアカウントだけ) |

## 環境変数

| 名前 | review-hook | review-worker |
|---|---|---|
| `REVIEW_BOT_BACKEND=gcp` | ○ | ○ |
| `REVIEW_BOT_ROLE` | `hook` | `worker` |
| `GOOGLE_CLOUD_PROJECT` | ○ | ○ |
| `REVIEW_BOT_WORKER_URL` | review-worker の URL | |
| `REVIEW_BOT_TASKS_SERVICE_ACCOUNT` | Cloud Tasks が名乗るサービスアカウント | |
| `GITHUB_WEBHOOK_SECRET` | Secret Manager から | |
| `GITHUB_APP_ID` | | ○ |
| `GITHUB_APP_PRIVATE_KEY` | | Secret Manager から |
| `GEMINI_API_KEY` | | Secret Manager から |

鍵は `--set-secrets` で環境変数として渡します。本体は環境変数か `*_FILE` しか読みません。

## 1 回だけの準備 (例)

```sh
gcloud tasks queues create review-jobs --location=asia-northeast1 \
  --max-concurrent-dispatches=1 --max-attempts=5
gcloud scheduler jobs create http review-redeliver --location=asia-northeast1 \
  --schedule="0 * * * *" --http-method=POST \
  --uri="https://<review-worker の URL>/cron/redeliver" \
  --oidc-service-account-email=<Scheduler 用のサービスアカウント>
```

`--max-instances=1` を両方のサービスに付けて、思わぬ費用が出ないようにします。
GCP の料金は無料の枠に収まる見込みですが、まだ実際に確かめていません。
