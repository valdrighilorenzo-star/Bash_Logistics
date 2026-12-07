import { describe, expect, it } from 'vitest'
import { aMicro, deMicro, fmtCant, paraCampo, sumar } from '../cantidades'
import { agruparConteo, lineasConSaldo, pendientes, resumenPublicacion } from '../conteo'
import type { Linea, Saldo } from '../tipos'

const linea = (id: string, cambios: Partial<Linea> = {}): Linea => ({
  id, documento_id: 'd', orden: 1, producto_id: 'p1', producto_codigo: 'A-100', producto_nombre: 'Producto de prueba',
  unidad: 'und', factor: 1, cantidad: 0, cantidad_base: 0, lote_codigo: null, lote_vencimiento: null, cantidad_sistema: 10,
  contada: true, updated_at: '2026-12-07T00:00:00Z', ...cambios,
})

describe('cantidades', () => {
  it('suma en millonésimas sin error binario', () => {
    expect(sumar([0.1, 0.2])).toBe('0.3')
    expect(deMicro(aMicro('-12.500000'))).toBe('-12.5')
    expect(aMicro(null)).toBe(0n)
  })

  it('muestra los decimales de la unidad y no esconde los que sobran', () => {
    expect(fmtCant(1234, 0)).toBe('1.234')
    expect(fmtCant('2', 2)).toBe('2,00')
    expect(fmtCant(0.125, 0)).toBe('0,125')
    expect(fmtCant(null)).toBe('—')
    expect(paraCampo('1234.500000')).toBe('1234,5')
  })
})

describe('ajuste por conteo', () => {
  it('dos líneas del mismo producto y lote suman: 6 + 4 contra 10 no tiene diferencia', () => {
    const g = agruparConteo([linea('a', { cantidad: 6, cantidad_base: 6 }), linea('b', { orden: 2, cantidad: 4, cantidad_base: 4 })])
    expect(g).toHaveLength(1)
    expect(g[0]).toMatchObject({ sistema: '10', contado: '10', diferencia: '0', lineas: ['a', 'b'] })
  })

  it('6 + 3 contra 10 saca 1; otro lote es otra clave', () => {
    const g = agruparConteo([
      linea('a', { cantidad_base: 6 }),
      linea('b', { orden: 2, cantidad_base: 3 }),
      linea('c', { orden: 3, lote_codigo: 'L-1', cantidad_sistema: 0, cantidad_base: 2 }),
    ])
    expect(g.map((x) => x.diferencia)).toEqual(['-1', '2'])
  })

  it('una serie contada en 0 es una serie que falta', () => {
    const g = agruparConteo([linea('a', { lote_codigo: 'S1', cantidad_sistema: 1, cantidad_base: 0 })])
    expect(g[0].diferencia).toBe('-1')
  })

  it('con una línea sin contar el grupo no tiene diferencia', () => {
    const lineas = [linea('a', { cantidad_base: 6 }), linea('b', { orden: 2, contada: false })]
    expect(agruparConteo(lineas)[0]).toMatchObject({ contado: null, diferencia: null })
    expect(pendientes(lineas)).toBe(1)
  })

  it('el resumen da la diferencia en un conteo y la suma en los demás', () => {
    const lineas = [linea('a', { cantidad_base: 6 }), linea('b', { orden: 2, cantidad_base: 3 })]
    expect(resumenPublicacion('conteo', lineas)).toEqual([{ producto_id: 'p1', codigo: 'A-100', nombre: 'Producto de prueba', cantidad: '-1' }])
    expect(resumenPublicacion('salida', lineas)[0].cantidad).toBe('9')
  })

  it('«Añadir productos con saldo» salta lo que ya está y los ceros, y respeta el tope', () => {
    const saldo = (producto_id: string, cantidad: number, lote_codigo: string | null = null) =>
      ({ producto_id, cantidad, lote_codigo, unidad_base: 'und' }) as Saldo
    const saldos = [saldo('p1', 10), saldo('p2', 0), saldo('p3', -2), saldo('p4', 1, 'L-1')]
    const r = lineasConSaldo('d', saldos, [linea('a', { orden: 4 })])
    expect(r.nuevas.map((n) => [n.producto_id, n.orden, n.contada, n.lote_codigo])).toEqual([
      ['p3', 5, false, null],
      ['p4', 6, false, 'L-1'],
    ])
    expect(r.fuera).toBe(0)
    expect(lineasConSaldo('d', saldos, [linea('a')], 2)).toMatchObject({ fuera: 1 })
  })
})
