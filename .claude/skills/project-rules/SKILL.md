---
name: project-rules
description: "stipula's own rules for code, text, and reviews. Read whenever writing, changing, or reviewing anything in this repo; where these and other rules differ, these hold."
---

# Project rules

## 公開

このリポジトリは誰でも読める。ファイル、コミットの文と作者、枝の名前、Issue、PR、コメント、CI のログのすべてで、次を守る。

- 開発者の発言を書かない。引用も、だれが何と言ったかの説明もしない。要ることは、仕様か決まりとして書く。
- 名前、メールアドレス、手元のパス、アカウントの番号、会話やセッションへのリンクを書かない。コミットの作者は noreply のアドレスにする。GitHub 上で PR をマージすると、作者にアカウントの表示名が入る。手元で `git merge --squash` し、エージェントの名前でコミットして push する。
- 非公開のほかのプロジェクトの名前、中身、課題を書かない。
- 本物のタスク、質問、決定を、見本やテストに使わない。作り物を使う。
- 鍵とトークンは secret にだけ置く。ログに出さない。
- 迷ったら書かずに、開発者に会話で聞く。

`scripts/check-public` は形で分かるものだけを見つける。言葉の中身は、push の前に書いた人が読み直す。

## 作り

- シンプルに作る。使うことが決まっていないものは足さない。
- エージェントとは標準の MCP と HTTP だけでつなぐ。hook など、特定のエージェントにしかない機能がないと動かないものを作らない。
