// 打包渲染器到 App 资源目录
//
// 入口是 React 页面（src/index.tsx），官方组件与样式通过 CSS Modules 一起打进来：
// esbuild 把 CSS 合并成 renderer.css，KaTeX 字体按 file loader 落到同级目录。

import { build } from 'esbuild'
import { mkdir, rm, readFile, writeFile } from 'node:fs/promises'
import path from 'node:path'

const outDir = path.resolve('../Sources/Resources/web')

await rm(outDir, { recursive: true, force: true })
await mkdir(outDir, { recursive: true })

// KaTeX 的样式同时声明 woff2 / woff / ttf 三份字体。WKWebView 只需要 woff2，
// 这里把另外两份的 src 删掉，省下约 700KB。
const katexCssOnlyWoff2 = {
  name: 'katex-css-woff2-only',
  setup(build) {
    build.onLoad({ filter: /katex\.min\.css$/ }, async (args) => {
      const css = await readFile(args.path, 'utf8')
      return {
        contents: css.replace(/,url\(fonts\/[^)]+\.(?:woff|ttf)\) format\("[a-z]+"\)/g, ''),
        loader: 'css',
      }
    })
  },
}

await build({
  entryPoints: ['src/index.tsx'],
  bundle: true,
  minify: true,
  format: 'iife',
  target: ['safari17'],
  jsx: 'automatic',
  outfile: path.join(outDir, 'renderer.js'),
  loader: {
    '.module.css': 'local-css',
    '.woff2': 'file',
    '.woff': 'file',
    '.ttf': 'file',
  },
  plugins: [katexCssOnlyWoff2],
  legalComments: 'none',
  logLevel: 'info',
})

const html = await readFile('src/index.html', 'utf8')
await writeFile(path.join(outDir, 'index.html'), html)

// 保留上游许可证：chat-demo / React / KaTeX / Prism / Mermaid 均为 MIT
await writeFile(
  path.join(outDir, 'NOTICE.txt'),
  [
    'renderer.js bundles the following MIT-licensed projects:',
    '- deepseek-ai/chat-demo (https://github.com/deepseek-ai/chat-demo)',
    '- react, react-dom (https://github.com/facebook/react)',
    '- katex (https://github.com/KaTeX/KaTeX)',
    '- prismjs (https://github.com/PrismJS/prism)',
    '- mermaid (https://github.com/mermaid-js/mermaid)',
    '- micromark / mdast utilities (https://github.com/micromark, https://github.com/syntax-tree)',
    '',
  ].join('\n')
)

console.log('renderer built →', outDir)
