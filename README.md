# stipula

人とコーディングエージェントが一緒に使う、タスク管理。自分で使うために作っている。

- 1 つのタスクを持てるセッションは 1 つだけ
- 先に要るものが済んだタスクだけが「始められる」に変わり、空いたセッションが取る
- 決めたことを、理由と一緒に残す
- 質問に iPhone から答える
- タスクが変わると、担当のセッションに届く

サーバーは Cloudflare Workers、エージェントの入口は MCP、アプリは SwiftUI。標準の MCP と HTTP だけを使い、特定のエージェントの機能には頼らない。

## 検査

```sh
scripts/check-public
scripts/test-deploy
scripts/check-words
(cd Server && pnpm install && pnpm check && pnpm test)
swift test --package-path Packages/Stipula
swift format lint --strict -r App Packages/Stipula/Sources/Screens Packages/Stipula/Sources/Stipula Packages/Stipula/Tests
```

## アプリ

`App/` と `Packages/Stipula/`。画面は `Screens`、中の動きは `Stipula`、サーバーとの通信は `scripts/generate-client` が `Server/openapi.json` から書く `ServerAPI`。`Screens` のほかは、Mac がなくても `swift test` で試せる。

Mac で `scripts/testflight` を動かすと、いまのコミットを TestFlight に送る。要る設定は、スクリプトの先頭に書いてある。

## 置き方

`main` に入ると、`.github/workflows/deploy.yml` が検査して `scripts/deploy` で Cloudflare に置く。リポジトリの secret は次の 2 つ。

- `CLOUDFLARE_API_TOKEN`: Workers と KV を置ける鍵
- `DEVELOPER_APPLE_ID`: 入れる人の、Apple のユーザー ID。アプリで初めてサインインした時に、断られた画面に出る。入れてから Deploy を手で動かす。それまでは誰も入れない。消しても、置いてある値は変わらない

CI のログは誰でも読めるので、置き場所のアドレスは出さない。

## いまの状態

`Server/src/store.ts` がタスクと、その担当、待ち、質問、合意、決定、履歴を持つ。`Server/src/tools.ts` がエージェントの使う MCP の道具、`Server/src/app.ts` がアプリの使う HTTP の口。アプリの口は「Appleでサインイン」で入り、secret の `DEVELOPER_APPLE_ID` に入れた人だけを通す。

エージェントは `/mcp` に OAuth でつなぐ。つなぐ時に開くページに番号が出て、同じ番号のものを iPhone で許可すると入れる(`Server/src/connect.ts`)。

アプリとの約束は `Server/openapi.json`。`Server/src/contract.ts` と `app.ts` から `pnpm openapi` で書き出し、Swift の通信のコードはここから生成する。手では直さない。
