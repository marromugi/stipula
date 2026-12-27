# stipula

人とコーディングエージェントが同じ台帳を読み書きする、タスク管理。自分で使うために作っている。

- 1 つのタスクを持てるセッションは 1 つだけ
- 決めたことを、理由と一緒に残す
- 質問に iPhone から答える
- タスクが変わると、担当のセッションに届く

サーバーは Cloudflare Workers、エージェントの入口は MCP、アプリは SwiftUI。標準の MCP と HTTP だけを使い、特定のエージェントの機能には頼らない。

## 検査

```sh
scripts/check-public
(cd Server && pnpm install && pnpm check && pnpm test)
```

## いまの状態

`Server/src/ledger.ts` が台帳、`Server/src/tools.ts` がエージェントの使う MCP の道具、`Server/src/app.ts` がアプリの使う HTTP の口。アプリの口は「Appleでサインイン」で入り、secret の `DEVELOPER_APPLE_ID` に入れた人だけを通す。MCP は、iPhone で許可する仕組みがまだないので、外からは呼べない。

アプリとの約束は `Server/openapi.json`。`Server/src/contract.ts` と `app.ts` から `pnpm openapi` で書き出し、Swift の通信のコードはここから生成する。手では直さない。
