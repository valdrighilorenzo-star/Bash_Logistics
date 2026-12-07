// Cantidades en unidad base (numeric(18,6)): se suman y restan en millonésimas
// enteras para no arrastrar el error de los decimales binarios.

import { fmtNumero } from '../../../lib/moneda'
import { aTextoComa } from '../../productos/lib/numeros'
import type { Numero } from './tipos'

const ESCALA = 1_000_000n

/** «12.5» o 12.5 → 12500000n. Un valor que no es un decimal vale 0. */
export function aMicro(n: Numero | null | undefined): bigint {
  const m = /^(-?)(\d+)(?:\.(\d+))?$/.exec(String(n ?? '').trim())
  if (!m) return 0n
  const v = BigInt(m[2]) * ESCALA + BigInt((m[3] ?? '').slice(0, 6).padEnd(6, '0'))
  return m[1] ? -v : v
}

/** 12500000n → «12.5». */
export function deMicro(v: bigint): string {
  const a = v < 0n ? -v : v
  const dec = String(a % ESCALA).padStart(6, '0').replace(/0+$/, '')
  return `${v < 0n ? '-' : ''}${a / ESCALA}${dec ? '.' + dec : ''}`
}

export const sumar = (lista: (Numero | null | undefined)[]): string => deMicro(lista.reduce<bigint>((s, n) => s + aMicro(n), 0n))

/** Con los decimales de la unidad y, si el valor trae más, todos los suyos. */
export function fmtCant(n: Numero | null | undefined, decimales = 0): string {
  if (n === null || n === undefined || n === '') return '—'
  const exacto = deMicro(aMicro(n))
  return fmtNumero(exacto, Math.max(decimales, (exacto.split('.')[1] ?? '').length))
}

/** Para un campo editable: coma decimal, sin miles. */
export const paraCampo = (n: Numero | null | undefined): string => (n === null || n === undefined || n === '' ? '' : aTextoComa(deMicro(aMicro(n))))
