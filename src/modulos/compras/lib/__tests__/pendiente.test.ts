import { describe, expect, it } from 'vitest'
import { enOtrosBorradores, enUnidadDeLinea, excedidas, hayPendiente, lineasParaRecibir, porProducto } from '../pendiente'
import type { LineaRecepcion, Pendiente } from '../tipos'

// 3 cajas de 12, 30 und recibidas: quedan 6 und, que no son media caja
const cajas: Pendiente = {
  orden_linea_id: 'ol1', producto_id: 'p1', producto_codigo: 'A-100', producto_nombre: 'Producto de prueba', producto_tipo: 'bien',
  unidad: 'caja', factor: 12, cantidad: 3, cantidad_base: 36, recibida_base: 30, en_borradores_base: 10, pendiente_base: 6,
  pendiente: 1, unidad_recibir: 'und', cantidad_recibir: 6,
}
const completa: Pendiente = { ...cajas, orden_linea_id: 'ol2', recibida_base: 36, pendiente_base: 0, cantidad_recibir: 0 }

const linea = (orden_linea_id: string, cantidad_base: number): LineaRecepcion => ({
  id: `x${cantidad_base}`, recepcion_id: 'r1', orden_linea_id, orden: 1, producto_id: 'p1', producto_codigo: 'A-100',
  producto_nombre: 'Producto de prueba', unidad: 'und', factor: 1, cantidad: cantidad_base, cantidad_base, lote_codigo: null,
  lote_vencimiento: null, updated_at: '2026-12-09T00:00:00Z',
})

describe('pendiente de una orden', () => {
  it('en la unidad de la línea solo si es exacto; si no, en la base', () => {
    expect(enUnidadDeLinea(36, cajas, 0, 'und')).toEqual({ cantidad: '3', unidad: 'caja' })
    expect(enUnidadDeLinea(6, cajas, 0, 'und')).toEqual({ cantidad: '6', unidad: 'und' })
    expect(enUnidadDeLinea(6, cajas, 1, 'und')).toEqual({ cantidad: '0.5', unidad: 'caja' })
    expect(enUnidadDeLinea(0, cajas, 0, 'und')).toEqual({ cantidad: '0', unidad: 'caja' })
  })

  it('Recibir propone lo que dice la base y salta las líneas completas', () => {
    expect(lineasParaRecibir([completa, cajas])).toEqual([{ orden_linea_id: 'ol1', orden: 1, unidad: 'und', cantidad: '6' }])
    expect(hayPendiente([completa])).toBe(false)
    expect(hayPendiente([completa, cajas])).toBe(true)
  })

  it('marca la sobre-recepción sumando las líneas de la misma línea de orden', () => {
    expect([...excedidas([linea('ol1', 4), linea('ol1', 2)], [cajas])]).toEqual([])
    expect([...excedidas([linea('ol1', 4), linea('ol1', 3)], [cajas])]).toEqual(['ol1'])
  })

  it('en otros borradores descuenta lo de esta recepción', () => {
    expect(enOtrosBorradores(cajas, [linea('ol1', 4)])).toBe('6')
    expect(enOtrosBorradores(cajas, [linea('ol1', 10)])).toBe('0')
  })

  it('suma por producto en unidad base', () => {
    expect(porProducto([linea('ol1', 4), linea('ol1', 2)], [cajas])).toEqual([
      { producto_id: 'p1', codigo: 'A-100', nombre: 'Producto de prueba', tipo: 'bien', cantidad_base: '6' },
    ])
  })
})
