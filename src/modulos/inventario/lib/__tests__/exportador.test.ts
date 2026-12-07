import { describe, expect, it } from 'vitest'
import { ListaCambiada } from '../errores'
import { DemasiadasFilas, filasKardex, filasSaldos, PAGINA_EXPORTAR, todosLosMovimientos, todosLosSaldos, TOPE_EXPORTAR } from '../exportador'
import type { Movimiento, Saldo } from '../tipos'

const saldo = (n: number, total: number): Saldo => ({
  producto_id: `p${n}`, producto_codigo: `A-${n}`, producto_nombre: 'Producto de prueba', unidad_base: 'und', bodega_id: 'b',
  bodega_codigo: 'PRINCIPAL', bodega_nombre: 'Bodega principal', lote_id: null, lote_codigo: null, vencimiento: null, cantidad: 2.5,
  minimo: null, maximo: null, nivel: null, costo_promedio: 100, valor: 250, moneda: 'COP', total,
})
const lista = (total: number, desde: number) => Array.from({ length: Math.max(0, Math.min(PAGINA_EXPORTAR, total - desde)) }, (_, i) => saldo(desde + i, total))

describe('exportación de saldos', () => {
  it('recorre todas las páginas', async () => {
    const r = await todosLosSaldos(async (desde) => lista(450, desde))
    expect(r).toHaveLength(450)
  })

  it('se detiene si el total cambia, si faltan filas o si hay demasiadas', async () => {
    await expect(todosLosSaldos(async (desde) => lista(desde ? 451 : 450, desde))).rejects.toThrow(ListaCambiada)
    await expect(todosLosSaldos(async (desde) => (desde ? [] : lista(450, 0)))).rejects.toThrow(ListaCambiada)
    await expect(todosLosSaldos(async () => [saldo(1, TOPE_EXPORTAR + 1)])).rejects.toThrow(DemasiadasFilas)
    await expect(todosLosSaldos(async () => [])).resolves.toEqual([])
  })

  it('columnas con coma decimal; las de costo solo con ver_costos', () => {
    const con = filasSaldos([saldo(1, 1)], true)
    expect(con[0]).toEqual(['Código', 'Producto', 'Bodega', 'Lote', 'Vence', 'Cantidad', 'Unidad', 'Costo promedio', 'Valor', 'Moneda'])
    expect(con[1]).toEqual(['A-1', 'Producto de prueba', 'PRINCIPAL', '', '', '2,5', 'und', '100', '250', 'COP'])
    const sin = filasSaldos([saldo(1, 1)], false)
    expect(sin[0]).not.toContain('Valor')
    expect(sin[1]).toHaveLength(sin[0].length)
  })
})

describe('exportación del kardex', () => {
  const mov = (movimiento_id: number): Movimiento => ({
    movimiento_id, fecha: '2026-12-01', documento_id: 'd', documento_tipo: 'entrada', documento_numero: 'EN-00001', desde_codigo: 'PROVEEDOR',
    hacia_codigo: 'PRINCIPAL', lote_codigo: null, entra: 10, sale: null, cantidad_acumulada: 10, revierte_id: null, costo_unitario: 100,
    valor: 1000, costo_promedio_despues: 100, moneda: 'COP',
  })

  it('pagina con el último movimiento de cada página', async () => {
    const pedidos: (number | null)[] = []
    const r = await todosLosMovimientos(async (despues) => {
      pedidos.push(despues)
      if (despues === null) return [mov(1), mov(2)]
      return despues === 2 ? [mov(3)] : []
    })
    // Una página más corta que la pedida no corta el recorrido
    expect(r.map((m) => m.movimiento_id)).toEqual([1, 2, 3])
    expect(pedidos).toEqual([null, 2, 3])
  })

  it('nombra las ubicaciones virtuales y marca los reversos', () => {
    const f = filasKardex([mov(1), { ...mov(2), revierte_id: 1 }], false)
    expect(f[1].slice(0, 10)).toEqual(['2026-12-01', 'EN-00001', 'Entrada', 'Proveedores', 'PRINCIPAL', '', '10', '', '10', ''])
    expect(f[2][9]).toBe('sí')
    expect(f[0]).not.toContain('Valor')
    expect(filasKardex([mov(1)], true)[1].slice(-4)).toEqual(['100', '1000', '100', 'COP'])
  })
})
