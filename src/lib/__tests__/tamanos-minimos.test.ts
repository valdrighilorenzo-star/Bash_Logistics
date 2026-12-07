import { readFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { describe, expect, it } from 'vitest'

// Ningún tamaño de letra por debajo de 12 px (0,75 rem) en src/**/*.css: ni en
// una declaración font-size o font ni en la escala --pal-texto-*.

const SRC = fileURLToPath(new URL('../../', import.meta.url))

function menores(css: string): string[] {
  const sinComentarios = css.replace(/\/\*[\s\S]*?\*\//g, '')
  const declaraciones = sinComentarios.match(/(?<![\w-])(font-size|font|--pal-texto-[\w-]+)\s*:[^;{}]+/g) ?? []
  return declaraciones.filter((d) => {
    // En el atajo font, lo que va tras «/» es el interlineado, no el tamaño
    const valor = d.slice(d.indexOf(':') + 1).replace(/\/\s*[^\s,]+/, '')
    return [...valor.matchAll(/(\d*\.?\d+)(px|rem)\b/g)].some(([, n, u]) => Number(n) < (u === 'px' ? 12 : 0.75))
  })
}

describe('tamaño mínimo de letra', () => {
  it('la comprobación detecta lo que está por debajo', () => {
    expect(menores('a { font-size: 11px }')).toHaveLength(1)
    expect(menores('a { font-size: .7rem; }')).toHaveLength(1)
    expect(menores('a { font: 600 10px/1 serif }')).toHaveLength(1)
    expect(menores('a { font: 16px/10px Arial }')).toEqual([])
    expect(menores(':root { --pal-texto-3xs: 0.625rem; }')).toHaveLength(1)
    expect(menores('a { font-size: 12px } b { font-size: 0.75rem }')).toEqual([])
  })

  it('ningún CSS de src baja de 12 px', () => {
    const archivos = readdirSync(SRC, { recursive: true, encoding: 'utf-8' }).filter((f) => f.endsWith('.css'))
    expect(archivos.length).toBeGreaterThan(0)
    expect(archivos.flatMap((f) => menores(readFileSync(join(SRC, f), 'utf-8')).map((d) => `${f}: ${d}`))).toEqual([])
  })
})
