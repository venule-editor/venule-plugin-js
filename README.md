# venule-js

JavaScript, TypeScript, JSX and TSX for [Venule](https://github.com/venule-editor/venule).

```sh
ven plugin add venule-editor/venule-plugin-js
```

It needs a Venule with [this change](https://github.com/venule-editor/venule/pull/26).

It brings colours, tags that close themselves in JSX, a language server for types, completion, imports and renaming, and these commands:

| Keys | What they do |
| --- | --- |
| `Space a k` | check the project with its linter: ESLint, Biome or Oxlint. `]d` goes to the next problem, `Space d` lists them |
| `Space a x` | let the linter fix this file |
| `Space a y` | check the types in the whole project with `tsc`, or `vue-tsc` if it is there |
| `Space a c` | pick a script from `package.json` or a command of npm, pnpm, Yarn or Bun, add to it and run it |
| `Space a j` | go from the code to its tests and back, or make a file for them |
| `Space a f` | format, with [Prettier](https://prettier.io) or Biome if the project has it, otherwise through the server |

All but `Space a j` work in Vue files too. The linters, `tsc` and the formatters are those in the project's `node_modules`.

`comp`, `state`, `effect`, `memo` and `map` and then `Tab` are snippets for React. More for JavaScript and TypeScript are in [venule-plugin-snippets](https://github.com/venule-editor/venule-plugin-snippets), and [venule-plugin-test](https://github.com/venule-editor/venule-plugin-test) runs Vitest and Jest with `Space a t`.

## Language server

```sh
npm install -g typescript-language-server typescript@6
```

It uses the TypeScript of the project if there is one. TypeScript 7 no longer has what this server needs, so in a project with TypeScript 7 it uses the one installed beside it. That is why version 6 is in the command.

TypeScript 7 has a server of its own, which is faster. It cannot help with Vue. To use it, run `npm install -g typescript` and set `server = "tsc"`.

## Settings

```toml
[plugins.venule-js]
linter = "auto"         # or "eslint", "biome", "oxlint"
manager = "auto"        # or "npm", "pnpm", "yarn", "bun"
# server = "tsc"        # the server of TypeScript 7
server = "off"          # without the language server
```

Shortcuts can be changed too, see [Plugins](https://github.com/venule-editor/venule/blob/main/docs/plugins.md#your-settings).

## Work on it

```sh
ven plugin add ~/code/venule-plugin-js     # links your folder
ven plugin test ~/code/venule-plugin-js    # runs the tests
```
