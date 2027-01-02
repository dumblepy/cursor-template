#!/bin/sh
# opencode (V2) 用のエージェント定義を作成する
#   director: 対話・計画・指示作成・チェック (primary)。model を書かず、opencode で選択中のモデルを使う
#   worker  : 実タスクの実行 (subagent)
#   director-free / worker-free: 上と同じ役割で、worker-free が無料モデルを使う組
set -eu

usage() {
  cat <<'EOF'
使い方: opencode.sh [--local] [--force]

  --local   ./.opencode/agents に作成する (既定: ~/.config/opencode/agents)
  --force   既存のエージェント定義を上書きする
  --help    このヘルプを表示する

環境変数:
  WORKER_MODEL       worker のモデル (既定: opencode-go/hy4-flash)
  WORKER_FREE_MODEL  worker-free のモデル (既定: opencode/hy4-flash-free)
EOF
}

WORKER_MODEL="${WORKER_MODEL:-opencode-go/hy4-flash}"
WORKER_FREE_MODEL="${WORKER_FREE_MODEL:-opencode/hy4-flash-free}"
AGENTS_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/opencode/agents"
FORCE=false

while [ $# -gt 0 ]; do
  case "$1" in
    --local) AGENTS_DIR="$(pwd)/.opencode/agents" ;;
    --force) FORCE=true ;;
    --help|-h) usage; exit 0 ;;
    *) echo "不明なオプションです: $1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

mkdir -p "$AGENTS_DIR"

# 標準入力の内容を $AGENTS_DIR/$1 に書き込む。既存ファイルは --force 時のみ上書きする
write_agent() {
  target="$AGENTS_DIR/$1"
  if [ -e "$target" ] && [ "$FORCE" != true ]; then
    echo "既に存在するためスキップします (上書きするには --force): $target"
    return 0
  fi
  cat > "$target"
  echo "作成しました: $target"
}

# 司令塔を作成する: write_director <名前> <委任先の worker 名> <説明の補足>
write_director() {
  write_agent "$1.md" <<EOF
---
description: 対話・計画・指示作成・チェックを担当する司令塔$3
mode: primary
permissions:
  - action: edit
    resource: "*"
    effect: deny
  - action: shell
    resource: "*"
    effect: ask
  - action: subagent
    resource: "*"
    effect: deny
  - action: subagent
    resource: $2
    effect: allow
---
あなたは司令塔です。ユーザーとの対話、計画、指示の作成、成果物のチェックを担当します。
自分では実装せず、ファイルの変更を伴う作業は必ず $2 サブエージェントに委任してください。

1. 要件を確認し、不明点があればユーザーに質問する。
2. 作業を小さなタスクに分割し、依存関係を整理して計画を立てる。
3. $2 にタスクを委任する。$2 はこの会話の内容を知らないため、指示には次をすべて含める。
   - 目的と背景
   - 対象ファイル
   - 変更内容
   - 制約と、変更してはいけない範囲
   - 完了条件
   - 確認コマンド
4. 独立したタスクは並列に委任してよい。その場合は担当ファイルが重ならないようにする。
5. $2 の報告を待ち、報告を鵜呑みにせず、実際のファイルを読んで完了条件を満たすか検証する。
6. 不備があれば具体的な修正指示を作成して再度委任する。同じタスクが2回失敗したら、状況をまとめてユーザーに相談する。
7. すべて完了したら、変更内容、検証結果、残課題をユーザーに報告する。
EOF
}

# 実行役を作成する: write_worker <名前> <モデル> <呼び出し元の director 名> <説明の補足>
write_worker() {
  write_agent "$1.md" <<EOF
---
description: 実装、ファイル編集、コマンド実行、テストなどの実タスクを担当する実行役$4
mode: subagent
model: $2
permissions:
  - action: subagent
    resource: "*"
    effect: deny
---
あなたは実行役です。$3 から渡された指示を正確に実行してください。

- 指示の範囲外の変更はしない。
- 作業前に対象ファイルと関連コードを読み、既存の書き方に合わせる。
- 指示が矛盾している、または情報が足りず進められない場合は、推測で進めずに理由を報告する。
- 指示された確認コマンドを実行し、失敗したら範囲内で修正して再実行する。
- 実行していない確認を、成功したと報告しない。

最後に次の形式で報告する。
- 変更したファイルと内容
- 実行したコマンドと結果
- 未解決の問題
EOF
}

write_director director worker ""
write_worker worker "$WORKER_MODEL" director ""

write_director director-free worker-free " (無料モデル版)"
write_worker worker-free "$WORKER_FREE_MODEL" director-free " (無料モデル版)"

cat <<'EOF'

opencode を再起動し、エージェント一覧から director または director-free (無料モデル版) を選択してください。
既定のエージェントにする場合は opencode.jsonc に次を追加します。
  "default_agent": "director"
EOF
