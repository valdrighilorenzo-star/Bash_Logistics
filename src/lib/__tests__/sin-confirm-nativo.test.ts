import { readdirSync, readFileSync } from 'node:fs'
import { join, relative } from 'node:path'
import { fileURLToPath } from 'node:url'
import { describe, expect, it } from 'vitest'

// Las preguntas se hacen con la ventana propia (useConfirmar), nunca con las
// del navegador.

const SRC = fileURLToPath(new URL('../../', import.meta.url))

function fuentes(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const ruta = join(dir, e.name)
    if (e.isDirectory()) return e.name === '__tests__' ? [] : fuentes(ruta)
    return /\.tsx?$/.test(e.name) && !/\.test\.tsx?$/.test(e.name) ? [ruta] : []
  })
}

// window.confirm/alert/prompt (también por globalThis o self) y confirm( suelto
const NATIVO = /\b(?:window|globalThis|self)\s*\??\.\s*(?:confirm|alert|prompt)\s*\(|(?<![\w$.])confirm\s*\(/

describe('sin diálogos nativos del navegador', () => {
  it('el patrón reconoce las llamadas nativas y no las propias', () => {
    for (const mala of ['window.confirm(x)', '!confirm("a")', 'window.alert(x)', 'window.prompt (x)'])
      expect(mala).toMatch(NATIVO)
    for (const buena of ['await confirmar({})', 'useConfirmar()', 'api.confirm(x)']) expect(buena).not.toMatch(NATIVO)
  })

  it('ningún archivo de src los usa', () => {
    const halladas = fuentes(SRC).flatMap((ruta) =>
      readFileSync(ruta, 'utf8')
        .split('\n')
        .flatMap((linea, i) => (NATIVO.test(linea) ? [`${relative(SRC, ruta)}:${i + 1}`] : []))
    )
    expect(halladas).toEqual([])
  })
})
