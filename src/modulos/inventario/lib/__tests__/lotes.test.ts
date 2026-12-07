import { describe, expect, it } from 'vitest'
import { leerLote, leerSeries, normalizarLote, ordenarLotes } from '../lotes'

describe('lotes y series', () => {
  it('normaliza como la base: sin espacios y en mayúsculas', () => {
    expect(normalizarLote(' l - 1 ')).toBe('L-1')
    expect(leerLote('')).toEqual({ ok: true, lote: null })
    expect(leerLote('l-1')).toEqual({ ok: true, lote: 'L-1' })
    expect(leerLote('-1').ok).toBe(false)
    expect(leerLote('a'.repeat(41)).ok).toBe(false)
  })

  it('una serie por renglón; las repetidas y las mal formadas se señalan', () => {
    expect(leerSeries('sn-1\r\n\n SN-2 ')).toEqual({ series: ['SN-1', 'SN-2'], errores: [] })
    const r = leerSeries('sn-1\nSN-1\nñ')
    expect(r.series).toEqual(['SN-1'])
    expect(r.errores).toHaveLength(2)
  })

  it('primero el que vence antes; sin vencimiento al final', () => {
    const l = (lote_codigo: string, vencimiento: string | null) => ({ lote_codigo, vencimiento })
    const orden = ordenarLotes([l('C', null), l('B', '2027-02-01'), l('A', '2027-03-01'), l('D', '2027-02-01')])
    expect(orden.map((x) => x.lote_codigo)).toEqual(['B', 'D', 'A', 'C'])
  })
})
