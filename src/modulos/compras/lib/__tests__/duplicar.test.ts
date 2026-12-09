import { describe, expect, it } from 'vitest'
import { copiarLinea } from '../duplicar'
import type { LineaOrden, ProductoDeLinea } from '../tipos'

const producto: ProductoDeLinea = { id: 'p1', codigo: 'A-100', nombre: 'Producto de prueba', unidad_base: 'und', impuesto: 'iva19' }
const linea: LineaOrden = {
  id: 'l1', orden_id: 'o1', orden: 1, producto_id: 'p1', producto_codigo: 'A-100', producto_nombre: 'Producto de prueba',
  unidad: 'caja', factor: 12, cantidad: 3, cantidad_base: 36, precio_unitario: 1200, precio_unitario_moneda: 'COP', subtotal: 3600,
  subtotal_moneda: 'COP', impuesto: 'iva19', porcentaje_impuesto: 19, cantidad_recibida_base: 0, notas: null,
  updated_at: '2026-12-09T00:00:00Z',
}
const clase = { clave: 'iva19', nombre: 'IVA', tipo: 'iva' as const, tratamiento: 'gravado' as const, porcentaje: 19, predeterminado: true, archivado_en: null }

describe('duplicar una línea', () => {
  it('con la misma conversión conserva unidad, cantidad y precio', () => {
    expect(copiarLinea(linea, producto, [{ producto_id: 'p1', unidad: 'caja', factor: 12 }], [clase])).toMatchObject({
      unidad: 'caja', cantidad: '3', precio_unitario: '1200', impuesto: 'iva19',
    })
  })

  it('si la unidad cambió o ya no está, pasa a la base y sin precio', () => {
    for (const conversiones of [[], [{ producto_id: 'p1', unidad: 'caja', factor: 24 }]]) {
      expect(copiarLinea(linea, producto, conversiones, [clase])).toMatchObject({ unidad: 'und', cantidad: '36', precio_unitario: null })
    }
  })

  it('una clase archivada no se copia', () => {
    expect(copiarLinea(linea, producto, [], [{ ...clase, archivado_en: '2026-12-01' }]).impuesto).toBeNull()
  })
})
