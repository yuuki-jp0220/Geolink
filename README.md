# GeoLink

招待制のグループ位置共有Webアプリです。スマートフォンのブラウザーで使うことを想定しています。

## 現在の状態

このリポジトリは初期構築段階です。画面・データベース定義・認証用Edge Functionを含みますが、Supabaseプロジェクトの作成と設定が完了するまではログインやリアルタイム共有は動作しません。

## 構成

- `index.html` — スマホ向け画面（Leaflet / OpenStreetMap）
- `supabase/schema.sql` — テーブル、RLS、アクセス制御
- `supabase/functions/username-auth/index.ts` — メールアドレスを使わないユーザー名認証
- `supabase/functions/session-heartbeat/index.ts` — 15日間の非利用チェック
- `supabase/config.toml` — Edge Function設定

## セットアップ概要

1. Supabaseで新しいプロジェクトを作成する
2. SQL Editorで `supabase/schema.sql` を実行する
3. Edge Functionsをデプロイする
4. Edge FunctionのSecretsに `SUPABASE_URL`、`SUPABASE_ANON_KEY`、`SUPABASE_SERVICE_ROLE_KEY` を設定する
5. `index.html` の `SUPABASE_URL` と `SUPABASE_ANON_KEY` に公開用設定値を入力する
6. GitHub Pagesを有効にする（Settings → Pages → Deploy from a branch → main / root）

**注意:** Service Role Key、パスワード、招待トークンの平文をGitHubへ登録しないでください。公開リポジトリのコードは誰でも閲覧できます。

## プライバシー設計

- 位置共有は本人が「位置共有を開始」を押した後だけ開始
- 共有停止時は最新位置データを削除
- 位置履歴は保存せず、各メンバーの最新位置だけを保持
- 同じグループの承認済みメンバーだけが位置を閲覧可能
- 位置共有はブラウザーを開いている間だけ。バックグラウンド追跡は行わない
- 15日間利用がなければ再ログインが必要
- ブラウザーの位置情報許可が必要

## 制限

GPS精度や更新間隔は端末・ブラウザー・通信状況に左右されます。HTTPSが必要です。GitHub Pages単体では認証・データ保存・リアルタイム通信は提供されません。
